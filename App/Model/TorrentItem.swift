import Foundation
import SwiftUI
import TorrentEngine

/// What a row shows. Built from an engine snapshot once a second.
struct TorrentItem: Identifiable, Equatable {
    enum Status: Equatable {
        case metadata, checking, downloading, paused, seeding, done, error

        /// "Готовые" filter: downloaded, seeding or not.
        var isComplete: Bool { self == .seeding || self == .done }
        var isRunning: Bool { self == .downloading || self == .seeding || self == .metadata || self == .checking }
    }

    enum Kind: Equatable { case disc, video, archive }

    enum PrimaryAction: Equatable { case pause, resume, retry }

    let id: TorrentID
    let name: String
    let kind: Kind
    let status: Status
    /// Ring fill, 0...1.
    let ring: Double
    let label: String
    let detail: String
    let detailIsError: Bool
    let primaryAction: PrimaryAction
    let downloadSpeed: Double
    let uploadSpeed: Double
    let eta: TimeInterval?
    let progress: Double
    let contentURL: URL
    let downloadDirectory: URL
    let sizeWhenDone: UInt64
    let leftUntilDone: UInt64
    let hasMetadata: Bool
    /// Error that a re-check of the data can fix ("files changed", "no data found").
    let needsVerify: Bool

    /// `kindHint` is the type of the biggest file, when the file list is known.
    init(_ t: TorrentSnapshot, kindHint: Kind? = nil, fileManager: FileManager = .default) {
        id = t.id
        name = t.name
        kind = kindHint ?? Self.kind(of: t.name)
        downloadSpeed = t.downloadSpeed
        uploadSpeed = t.uploadSpeed
        eta = t.eta
        progress = t.progress
        contentURL = t.contentURL
        downloadDirectory = t.downloadDirectory
        sizeWhenDone = t.sizeWhenDone
        leftUntilDone = t.leftUntilDone
        hasMetadata = t.metadataProgress >= 1
        needsVerify = (t.errorMessage ?? "").localizedCaseInsensitiveContains("No data found")

        let got = Format.size(Double(t.downloadedBytes))
        let total = Format.size(Double(t.sizeWhenDone))
        let sep = "  ·  "

        switch t.status {
        case .error:
            status = .error
            ring = 1
            label = String(localized: "Ошибка")
            detail = ErrorText.describe(t, fileManager: fileManager)
            primaryAction = .retry
        case .fetchingMetadata:
            status = .metadata
            ring = 0.25
            label = String(localized: "Метаданные…")
            let peers = Plural.peers(t.peersConnected)
            detail = String(localized: "Размер пока неизвестен") + sep + peers
            primaryAction = .pause
        case .checking:
            status = .checking
            ring = t.checkProgress
            label = String(localized: "Проверка \(Format.percent(t.checkProgress))")
            let checked = Format.size(Double(t.sizeWhenDone) * t.checkProgress)
            detail = String(localized: "Проверено \(checked) из \(total)")
            primaryAction = .pause
        case .downloading, .queued:
            status = .downloading
            ring = t.progress
            label = Format.percent(t.progress)
            var parts = [String(localized: "\(got) из \(total)")]
            if t.peersConnected == 0 && t.downloadSpeed < 1 {
                parts.append(String(localized: "Ищем участников…"))
            } else {
                parts.append("↓ " + Format.speed(t.downloadSpeed))
                if let eta = t.eta { parts.append(String(localized: "осталось \(Format.duration(eta))")) }
            }
            detail = parts.joined(separator: sep)
            primaryAction = .pause
        case .seeding:
            status = .seeding
            ring = 1
            label = String(localized: "Раздача")
            detail = total + sep + String(localized: "раздаётся") + sep + "↑ " + Format.speed(t.uploadSpeed)
            primaryAction = .pause
        case .paused, .finished:
            if t.status == .finished || (t.progress >= 1 && t.metadataProgress >= 1) {
                status = .done
                ring = 1
                label = String(localized: "Готово")
                detail = total + sep + String(localized: "рейтинг \(Format.ratio(t.ratio))")
            } else {
                status = .paused
                ring = t.progress
                label = String(localized: "Пауза")
                detail = t.metadataProgress >= 1
                    ? String(localized: "\(got) из \(total)") + sep + String(localized: "на паузе")
                    : String(localized: "Размер пока неизвестен") + sep + String(localized: "на паузе")
            }
            primaryAction = .resume
        }
        detailIsError = status == .error
    }

    static func kind(of name: String) -> Kind {
        let ext = (name as NSString).pathExtension.lowercased()
        if ["iso", "dmg", "img", "pkg"].contains(ext) { return .disc }
        if ["mkv", "mp4", "avi", "mov", "m4v", "webm", "wmv", "ts"].contains(ext) { return .video }
        let lower = name.lowercased()
        if ["1080p", "2160p", "720p", "4k", "bdrip", "webrip", "hdtv"].contains(where: lower.contains) { return .video }
        return .archive
    }
}

/// Turns engine errors into plain words (PRD, section 6, "Тексты ошибок").
enum ErrorText {
    static func describe(_ t: TorrentSnapshot, fileManager: FileManager = .default) -> String {
        let folder = t.downloadDirectory
        let message = t.errorMessage ?? ""

        if !fileManager.fileExists(atPath: folder.path) {
            if let volume = externalVolume(of: folder), !fileManager.fileExists(atPath: volume.path) {
                return String(localized: "Папка недоступна — внешний диск отключён")
            }
            return String(localized: "Папка «\(folder.lastPathComponent)» не найдена")
        }
        if message.localizedCaseInsensitiveContains("No space") {
            let free = freeSpace(at: folder) ?? 0
            let need = Double(t.leftUntilDone) - Double(free)
            if need > 0 {
                return String(localized: "Не хватает места — нужно ещё \(Format.size(need))")
            }
            return String(localized: "Не хватает места на диске")
        }
        if message.localizedCaseInsensitiveContains("Permission denied")
            || message.localizedCaseInsensitiveContains("Operation not permitted")
            || message.localizedCaseInsensitiveContains("Read-only") {
            return String(localized: "Нет доступа к папке «\(folder.lastPathComponent)»")
        }
        if message.localizedCaseInsensitiveContains("No data found") {
            return String(localized: "Часть файлов изменилась — докачаем заново")
        }
        return message.isEmpty
            ? String(localized: "Загрузка остановилась")
            : String(localized: "Загрузка остановилась: \(message)")
    }

    /// /Volumes/<Name> for folders on external drives.
    static func externalVolume(of folder: URL) -> URL? {
        let parts = folder.standardizedFileURL.pathComponents
        guard parts.count >= 3, parts[1] == "Volumes" else { return nil }
        return URL(fileURLWithPath: "/Volumes/\(parts[2])", isDirectory: true)
    }

    static func freeSpace(at folder: URL) -> Int64? {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        // Disk images and some external drives report 0 for "important usage"; use the plain figure then.
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }
}

enum Plural {
    /// The language the app runs in (follows the system, PRD: ru or en).
    static var isRussian: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("ru") ?? true }

    /// "найдено 1 пир / 3 пира / 6 пиров" in Russian, plain plural otherwise.
    static func peers(_ n: Int) -> String {
        if isRussian {
            let forms = ("пир", "пира", "пиров")
            let word = russian(n, forms.0, forms.1, forms.2)
            return n == 1 ? "найден 1 \(word)" : "найдено \(n) \(word)"
        }
        return n == 1 ? "1 peer found" : "\(n) peers found"
    }

    static func russian(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return one }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return few }
        return many
    }

    static func torrents(_ n: Int) -> String {
        if isRussian {
            return "\(n) " + russian(n, "торрент", "торрента", "торрентов")
        }
        return n == 1 ? "1 torrent" : "\(n) torrents"
    }

    static func downloading(_ n: Int) -> String {
        if isRussian {
            return "\(n) " + russian(n, "загружается", "загружаются", "загружаются")
        }
        return "\(n) downloading"
    }
}
