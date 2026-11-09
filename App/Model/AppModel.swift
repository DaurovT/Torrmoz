import AppKit
import Observation
import SwiftUI
import TorrentEngine
import UniformTypeIdentifiers

enum Filter: Int, CaseIterable, Identifiable {
    case all, active, done
    var id: Int { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .all: "Все"
        case .active: "Активные"
        case .done: "Готовые"
        }
    }

    func includes(_ item: TorrentItem) -> Bool {
        switch self {
        case .all: true
        case .active: !item.status.isComplete
        case .done: item.status.isComplete
        }
    }
}

struct DeleteRequest: Identifiable {
    let id = UUID()
    let ids: [TorrentID]
    let title: String
    let message: String
}

/// App state and every user action. Lives for the whole app run.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    private(set) var engine: TorrentEngine?
    private(set) var startupError: String?

    private(set) var items: [TorrentItem] = []
    var filter: Filter = .all
    var selection: Set<TorrentID> = []
    /// Total download speed for the last 60 seconds, oldest first (PRD P4).
    private(set) var downHistory: [Double] = Array(repeating: 0, count: 60)
    private(set) var totalDown: Double = 0
    private(set) var totalUp: Double = 0
    private(set) var freeSpace: Int64?
    var addQueue: [AddRequest] = []
    var deleteRequest: DeleteRequest?
    var alertMessage: String?
    private(set) var highlighted: TorrentID?
    var showFirstLaunchBanner = false
    /// Set by the main window so the app can bring it back (Dock click, new torrent).
    var openMainWindow: (() -> Void)?

    private let sleepGuard = SleepGuard()
    private var lastStatus: [TorrentID: TorrentItem.Status] = [:]
    private var waitingForFolder: Set<TorrentID> = []
    /// Icon type per torrent, from its biggest file (worked out once).
    private var kinds: [TorrentID: TorrentItem.Kind] = [:]
    private var started = false
    private var tasks: [Task<Void, Never>] = []

    init(settings: AppSettings = .shared) {
        self.settings = settings
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let configDirectory = support.appending(path: "TorrMoz", directoryHint: .isDirectory)
        do {
            let engine = try TransmissionEngine(configDirectory: configDirectory, downloadDirectory: settings.downloadFolder)
            self.engine = engine
            applyLimit()
            Notifier.shared.activate()
            WidgetBridge.listen(model: self)
            tasks.append(Task { [weak self] in
                for await event in engine.events {
                    self?.handle(event)
                }
            })
            tasks.append(Task { [weak self] in
                while !Task.isCancelled {
                    self?.refresh()
                    try? await Task.sleep(for: .seconds(1))
                }
            })
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didMountNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.retryWaitingForFolder() }
            }
        } catch {
            startupError = error.localizedDescription
        }
        showFirstLaunchBanner = !settings.askedToBeDefaultApp && !DefaultApp.isDefaultForMagnet
    }

    /// Saves resume data. Takes at most 5 seconds (PRD: exit metric).
    func shutdown() {
        tasks.forEach { $0.cancel() }
        sleepGuard.update(keepAwake: false)
        sleepGuard.update(busy: false)
        engine?.close()
    }

    // MARK: Reading

    var visibleItems: [TorrentItem] { items.filter(filter.includes) }

    func count(_ filter: Filter) -> Int { items.filter(filter.includes).count }

    var downloadingCount: Int { items.filter { $0.status == .downloading || $0.status == .metadata }.count }

    var hasRunning: Bool { items.contains { $0.status.isRunning } }

    /// Progress of everything not yet downloaded, 0...1 (menu bar icon, widgets).
    var overallProgress: Double {
        let unfinished = items.filter { !$0.status.isComplete }
        let wanted = unfinished.reduce(0.0) { $0 + Double($1.sizeWhenDone) }
        let left = unfinished.reduce(0.0) { $0 + Double(min($1.leftUntilDone, $1.sizeWhenDone)) }
        return wanted > 0 ? (wanted - left) / wanted : (items.isEmpty ? 0 : 1)
    }

    func item(_ id: TorrentID) -> TorrentItem? { items.first { $0.id == id } }

    func refresh() {
        guard let engine else { return }
        let pending = Set(addQueue.map(\.torrentID))
        let snapshots = engine.torrents()

        for request in addQueue where !request.hasMetadata {
            if let snap = snapshots.first(where: { $0.id == request.torrentID }), snap.metadataProgress >= 1 {
                metadataArrived(for: request)
            }
        }

        let all = snapshots
            .filter { !pending.contains($0.id) }
            .map { TorrentItem($0, kindHint: kind(of: $0, engine: engine)) }
            .sorted { $0.id.rawValue > $1.id.rawValue }

        for item in all {
            let before = lastStatus[item.id]
            if item.status == .error {
                if before != nil, before != .error {
                    Notifier.shared.downloadStopped(name: item.name, reason: item.detail)
                }
                if !FileManager.default.fileExists(atPath: item.downloadDirectory.path) {
                    waitingForFolder.insert(item.id)
                }
            }
        }
        lastStatus = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.status) })
        items = all
        retryWaitingForFolder()

        totalDown = all.reduce(0) { $0 + $1.downloadSpeed }
        totalUp = all.reduce(0) { $0 + $1.uploadSpeed }
        downHistory.append(totalDown)
        downHistory.removeFirst(max(0, downHistory.count - 60))
        freeSpace = ErrorText.freeSpace(at: settings.downloadFolder)

        let ids = Set(all.map(\.id))
        if !selection.isSubset(of: ids) { selection.formIntersection(ids) }

        DockBadge.show(downloading: downloadingCount)
        sleepGuard.update(keepAwake: settings.preventSleep && downloadingCount > 0)
        sleepGuard.update(busy: hasRunning)
        WidgetBridge.publish(from: self)
        #if DEBUG
        DebugState.write(self)
        #endif
    }

    private func kind(of snapshot: TorrentSnapshot, engine: TorrentEngine) -> TorrentItem.Kind? {
        if let known = kinds[snapshot.id] { return known }
        guard snapshot.metadataProgress >= 1,
              let biggest = engine.files(of: snapshot.id).max(by: { $0.length < $1.length }) else { return nil }
        let kind = TorrentItem.kind(of: biggest.path)
        kinds[snapshot.id] = kind
        return kind
    }

    // MARK: Engine events

    private func handle(_ event: EngineEvent) {
        switch event {
        case .metadataReady(let id):
            if let request = addQueue.first(where: { $0.torrentID == id }) {
                metadataArrived(for: request)
            }
        case .completed(let id):
            guard let engine, let snap = engine.snapshot(of: id) else { return }
            if !settings.seedAfterDownload {
                engine.stop(id)
            }
            Notifier.shared.downloadFinished(name: snap.name, size: Format.size(snap.sizeWhenDone), file: snap.contentURL)
            refresh()
        }
    }

    /// Magnet link got its file list while the add window is open: hold the download
    /// until the user picks files (PRD US1).
    private func metadataArrived(for request: AddRequest) {
        guard let engine, !request.hasMetadata else { return }
        engine.stop(request.torrentID)
        let snap = engine.snapshot(of: request.torrentID)
        request.load(name: snap?.name ?? request.name, files: engine.files(of: request.torrentID))
    }

    // MARK: Adding (PRD P1, P2)

    enum Source {
        case file(URL)
        case magnet(String)
    }

    /// Accepts .torrent files and magnet: URLs from Finder, the Dock, drag and drop or a browser.
    func open(_ urls: [URL]) {
        for url in urls {
            if url.scheme?.lowercased() == "magnet" {
                add(.magnet(url.absoluteString))
            } else if url.isFileURL, url.pathExtension.lowercased() == "torrent" {
                add(.file(url))
            }
        }
    }

    func add(_ source: Source) {
        guard let engine else { return }
        Notifier.shared.requestPermissionIfNeeded()
        let known = Set(items.map(\.id))
        let pending = Set(addQueue.map(\.torrentID))
        let interactive = settings.showAddWindow
        do {
            let id: TorrentID
            let isMagnet: Bool
            switch source {
            case .file(let url):
                isMagnet = false
                id = try engine.addTorrentFile(at: url, downloadDirectory: settings.downloadFolder, paused: interactive)
            case .magnet(let link):
                isMagnet = true
                // Must run to fetch the file list; it is paused again once the list arrives.
                id = try engine.addMagnet(link, downloadDirectory: settings.downloadFolder, paused: false)
            }
            if known.contains(id) {
                showDuplicate(id)
                return
            }
            if pending.contains(id) { return }
            guard interactive else {
                engine.start(id)
                refresh()
                return
            }
            let snap = engine.snapshot(of: id)
            let request = AddRequest(
                torrentID: id,
                isMagnet: isMagnet,
                name: snap.map { Self.readableName($0.name, isMagnet: isMagnet) } ?? String(localized: "Без названия"),
                folder: settings.downloadFolder
            )
            if let snap, snap.metadataProgress >= 1 {
                if isMagnet { engine.stop(id) }
                request.load(name: snap.name, files: engine.files(of: id))
            }
            addQueue.append(request)
            bringWindowForward()
        } catch {
            switch source {
            case .file: alertMessage = String(localized: "Файл не похож на торрент")
            case .magnet: alertMessage = String(localized: "Ссылка не похожа на magnet")
            }
        }
    }

    /// Magnet "dn" comes URL-encoded ("Tears+of+Steel") until the real name arrives.
    static func readableName(_ name: String, isMagnet: Bool) -> String {
        guard isMagnet else { return name }
        let spaced = name.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    func confirm(_ request: AddRequest) {
        guard let engine else { return }
        let id = request.torrentID
        if request.hasMetadata {
            let unwanted = request.unwantedIndices
            if !unwanted.isEmpty { engine.setFiles(unwanted, wanted: false, in: id) }
        }
        if request.folder.standardizedFileURL != settings.downloadFolder.standardizedFileURL {
            engine.setDownloadDirectory(request.folder, for: id)
        }
        settings.remember(folder: request.folder)
        engine.start(id)
        addQueue.removeAll { $0 === request }
        refresh()
        selection = [id]
    }

    func cancel(_ request: AddRequest) {
        try? engine?.remove(request.torrentID, deleteData: request.isMagnet && request.hasMetadata)
        addQueue.removeAll { $0 === request }
    }

    /// ⌘O.
    func chooseTorrentFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.torrentFile]
        panel.allowsMultipleSelection = true
        panel.message = String(localized: "Выберите .torrent-файлы")
        if panel.runModal() == .OK { open(panel.urls) }
    }

    /// ⌘V: magnet links or .torrent files from the clipboard.
    func paste() {
        let board = NSPasteboard.general
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !files.isEmpty {
            open(files)
            return
        }
        let text = board.string(forType: .string) ?? ""
        let links = text.split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.lowercased().hasPrefix("magnet:") }
        if links.isEmpty {
            alertMessage = String(localized: "В буфере обмена нет magnet-ссылки")
        }
        links.forEach { add(.magnet($0)) }
    }

    private func showDuplicate(_ id: TorrentID) {
        filter = .all
        selection = [id]
        highlighted = id
        bringWindowForward()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.highlighted == id { self?.highlighted = nil }
        }
    }

    func bringWindowForward() {
        NSApp.activate()
        if !NSApp.windows.contains(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }) {
            openMainWindow?()
        }
    }

    // MARK: Actions (PRD P5)

    /// The round button in a row.
    func primaryAction(_ item: TorrentItem) {
        guard let engine else { return }
        switch item.primaryAction {
        case .pause: engine.stop(item.id)
        case .resume: engine.start(item.id)
        case .retry: retry(item.id)
        }
        refresh()
    }

    func retry(_ id: TorrentID) {
        guard let engine, let item = item(id) else { return }
        if item.needsVerify { engine.verify(id) }
        engine.start(id)
        waitingForFolder.remove(id)
    }

    /// Space: pause the selection if anything in it runs, otherwise resume it.
    func togglePause(_ ids: Set<TorrentID>) {
        guard let engine else { return }
        let chosen = items.filter { ids.contains($0.id) }
        if chosen.contains(where: { $0.status.isRunning }) {
            chosen.filter { $0.status.isRunning }.forEach { engine.stop($0.id) }
        } else {
            chosen.forEach { $0.status == .error ? retry($0.id) : engine.start($0.id) }
        }
        refresh()
    }

    /// Widget and toolbar "Пауза всех": pauses everything running, or resumes what is paused.
    func pauseOrResumeAll() {
        guard let engine else { return }
        if hasRunning {
            items.filter { $0.status.isRunning }.forEach { engine.stop($0.id) }
        } else {
            items.filter { $0.status == .paused }.forEach { engine.start($0.id) }
        }
        refresh()
    }

    func revealInFinder(_ ids: Set<TorrentID>) {
        let urls = items.filter { ids.contains($0.id) }.map { item in
            FileManager.default.fileExists(atPath: item.contentURL.path) ? item.contentURL : item.downloadDirectory
        }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func copyMagnetLinks(_ ids: Set<TorrentID>) {
        guard let engine else { return }
        let links = items.filter { ids.contains($0.id) }.compactMap { engine.magnetLink(of: $0.id) }
        guard !links.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.joined(separator: "\n"), forType: .string)
    }

    /// ⌫ removes at once; ⌥⌘⌫ asks first and moves files to the Trash (US7).
    func requestRemove(_ ids: Set<TorrentID>, withFiles: Bool) {
        let chosen = items.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        guard withFiles else {
            remove(chosen.map(\.id), withFiles: false)
            return
        }
        let size = Format.size(Double(chosen.reduce(0) { $0 + $1.sizeWhenDone - min($1.leftUntilDone, $1.sizeWhenDone) }))
        let title = chosen.count == 1
            ? String(localized: "Удалить «\(chosen[0].name)» вместе с файлами?")
            : String(localized: "Удалить \(Plural.torrents(chosen.count)) вместе с файлами?")
        let message = chosen.count == 1
            ? String(localized: "\(size) файлов будут перемещены в Корзину. Торрент пропадёт из списка.")
            : String(localized: "\(size) файлов будут перемещены в Корзину. Торренты пропадут из списка.")
        deleteRequest = DeleteRequest(ids: chosen.map(\.id), title: title, message: message)
    }

    func remove(_ ids: [TorrentID], withFiles: Bool) {
        guard let engine else { return }
        var failed: [String] = []
        for id in ids {
            do {
                try engine.remove(id, deleteData: withFiles)
            } catch {
                failed.append(item(id)?.name ?? id.description)
            }
        }
        selection.subtract(ids)
        if !failed.isEmpty {
            alertMessage = String(localized: "Не удалось переместить в Корзину: \(failed.joined(separator: ", "))")
        }
        refresh()
    }

    // MARK: Speed limit (PRD P6)

    func toggleLimit() {
        settings.limitEnabled.toggle()
        applyLimit()
    }

    func applyLimit() {
        engine?.setSpeedLimit(settings.limitEnabled ? settings.speedLimit : nil)
        WidgetBridge.publish(from: self)
    }

    // MARK: Disk came back (PRD 9.2)

    private func retryWaitingForFolder() {
        guard let engine, !waitingForFolder.isEmpty else { return }
        for id in waitingForFolder {
            guard let item = item(id) else {
                waitingForFolder.remove(id)
                continue
            }
            if FileManager.default.fileExists(atPath: item.downloadDirectory.path) {
                waitingForFolder.remove(id)
                engine.start(id)
            }
        }
    }

    // MARK: First launch (design: FirstLaunch)

    func acceptDefaultApp() {
        settings.askedToBeDefaultApp = true
        showFirstLaunchBanner = false
        Task { await DefaultApp.makeDefault() }
    }

    func dismissFirstLaunchBanner() {
        settings.askedToBeDefaultApp = true
        showFirstLaunchBanner = false
    }
}

#if DEBUG
/// Debug builds only: the visible state as JSON in ~/Library/Caches, so it can be checked
/// from the terminal without looking at the screen.
@MainActor
enum DebugState {
    static func write(_ model: AppModel) {
        let rows = model.items.map { ["name": $0.name, "status": "\($0.status)", "label": $0.label, "detail": $0.detail] }
        let state: [String: Any] = [
            "rows": rows,
            "limit": model.settings.limitEnabled,
            "free": model.freeSpace.map { Format.size(Double($0)) } ?? "—",
            "down": Format.speed(model.totalDown),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) else { return }
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "TorrMoz-debug-state.json")
        try? data.write(to: url, options: .atomic)
    }
}
#endif
