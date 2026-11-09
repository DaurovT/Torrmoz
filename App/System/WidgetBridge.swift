import Foundation
import TorrentEngine
import WidgetKit

/// Hands the current state to the desktop widgets (stage 2, PRD P8) and listens to their buttons.
///
/// macOS limits how often widgets redraw, so the snapshot file is rewritten every few seconds,
/// but the widgets are asked to reload only on events (added, finished, paused, limit) or once a minute.
@MainActor
enum WidgetBridge {
    private static var lastWrite = Date.distantPast
    private static var lastReload = Date.distantPast
    private static var lastSignature = ""
    private static var listening = false

    static func publish(from model: AppModel) {
        let now = Date()
        let snapshot = makeSnapshot(from: model, at: now)
        let signature = signature(of: snapshot)
        let changed = signature != lastSignature
        guard changed || now.timeIntervalSince(lastWrite) >= 5 else { return }

        AppGroup.write(snapshot)
        lastWrite = now
        if changed || now.timeIntervalSince(lastReload) >= 60 {
            WidgetCenter.shared.reloadAllTimelines()
            lastReload = now
            lastSignature = signature
        }
    }

    /// Starts listening to "Пауза всех" and "Лимит" from the large widget.
    static func listen(model: AppModel) {
        guard !listening else { return }
        listening = true
        for command in WidgetCommand.allCases {
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(), nil,
                { _, _, name, _, _ in
                    guard let raw = name?.rawValue as String?, let command = WidgetCommand(rawValue: raw) else { return }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { WidgetBridge.handle(command) }
                    }
                },
                command.rawValue as CFString, nil, .deliverImmediately
            )
        }
    }

    private static func handle(_ command: WidgetCommand) {
        let model = AppModel.shared
        switch command {
        case .pauseAll: model.pauseOrResumeAll()
        case .toggleLimit: model.toggleLimit()
        }
        lastSignature = ""
        publish(from: model)
    }

    // MARK: Building

    private static func makeSnapshot(from model: AppModel, at date: Date) -> WidgetSnapshot {
        let items = model.items
        let unfinished = items.filter { !$0.status.isComplete }
        let left = unfinished.reduce(0.0) { $0 + Double(min($1.leftUntilDone, $1.sizeWhenDone)) }
        let progress = model.overallProgress
        let eta: Double? = model.totalDown > 1000 && left > 0 ? left / model.totalDown : nil

        func rank(_ item: TorrentItem) -> Int {
            switch item.status {
            case .downloading, .metadata, .checking: 0
            case .error: 1
            case .paused: 2
            case .seeding, .done: 3
            }
        }
        let top = items.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .prefix(4)
            .map { WidgetSnapshot.Item($0.element) }

        // 12 samples, one per 5 seconds of the last minute.
        let history = stride(from: 4, to: model.downHistory.count, by: 5).map { model.downHistory[$0] }

        return WidgetSnapshot(
            updatedAt: date,
            downloadSpeed: model.totalDown,
            uploadSpeed: model.totalUp,
            limitEnabled: model.settings.limitEnabled,
            limitDownloadKBps: model.settings.speedLimit.downloadKBps,
            limitUploadKBps: model.settings.speedLimit.uploadKBps,
            history: history,
            items: Array(top),
            totalCount: items.count,
            downloadingCount: model.downloadingCount,
            pausedCount: items.filter { $0.status == .paused }.count,
            completeCount: items.filter { $0.status.isComplete }.count,
            overallProgress: progress,
            overallETA: eta,
            accent: model.settings.accent.rawValue
        )
    }

    /// Changes that deserve an immediate widget reload.
    private static func signature(of s: WidgetSnapshot) -> String {
        let items = s.items.map { "\($0.id):\($0.status.rawValue):\(Int($0.progress * 20))" }.joined(separator: ",")
        return "\(s.totalCount)|\(s.downloadingCount)|\(s.pausedCount)|\(s.completeCount)|\(s.limitEnabled)|\(s.accent)|\(items)"
    }
}

extension WidgetSnapshot.Item {
    init(_ item: TorrentItem) {
        let status: WidgetSnapshot.Status = switch item.status {
        case .metadata: .metadata
        case .checking: .checking
        case .downloading: .downloading
        case .paused: .paused
        case .seeding: .seeding
        case .done: .done
        case .error: .error
        }
        self.init(
            id: item.id.rawValue, name: item.name, status: status, progress: item.progress,
            downloadSpeed: item.downloadSpeed, uploadSpeed: item.uploadSpeed, eta: item.eta
        )
    }
}
