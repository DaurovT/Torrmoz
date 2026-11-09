import Foundation

/// What the desktop widgets show (PRD P8). The app writes it to the App Group container;
/// the widget only reads it. macOS redraws widgets rarely, so the snapshot carries
/// percent and time left rather than an exact live speed.
struct WidgetSnapshot: Codable, Sendable, Equatable {
    enum Status: String, Codable, Sendable {
        case metadata, checking, downloading, paused, seeding, done, error
    }

    struct Item: Codable, Sendable, Equatable, Identifiable {
        var id: Int32
        var name: String
        var status: Status
        var progress: Double
        var downloadSpeed: Double
        var uploadSpeed: Double
        var eta: Double?
    }

    var updatedAt: Date
    var downloadSpeed: Double
    var uploadSpeed: Double
    var limitEnabled: Bool
    var limitDownloadKBps: Int
    var limitUploadKBps: Int
    /// Download speed samples, oldest first (medium widget graph).
    var history: [Double]
    /// Up to four torrents: active first, then paused and errors, then finished.
    var items: [Item]
    var totalCount: Int
    var downloadingCount: Int
    var pausedCount: Int
    var completeCount: Int
    /// Progress of everything not yet downloaded, 0...1.
    var overallProgress: Double
    var overallETA: Double?
    var accent: String

    static let empty = WidgetSnapshot(
        updatedAt: .distantPast, downloadSpeed: 0, uploadSpeed: 0, limitEnabled: false,
        limitDownloadKBps: 1000, limitUploadKBps: 250, history: [], items: [], totalCount: 0,
        downloadingCount: 0, pausedCount: 0, completeCount: 0, overallProgress: 0, overallETA: nil, accent: "indigo"
    )

    var hasUnfinished: Bool { totalCount > completeCount }
    var allDone: Bool { totalCount > 0 && !hasUnfinished }
    var allPaused: Bool { hasUnfinished && downloadingCount == 0 }
}

/// Shared container between the app and the widget extension.
enum AppGroup {
    /// Team-prefixed group id, set in Info.plist from the build settings.
    static var identifier: String {
        Bundle.main.object(forInfoDictionaryKey: "TorrMozAppGroup") as? String ?? ""
    }

    static var snapshotURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)?
            .appending(path: "widget-snapshot.json")
    }

    static func read() -> WidgetSnapshot? {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    static func write(_ snapshot: WidgetSnapshot) {
        guard let url = snapshotURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// Widget buttons → running app, via system-wide (Darwin) notifications.
/// They work without opening the app window (PRD US4).
enum WidgetCommand: String, CaseIterable, Sendable {
    case pauseAll = "app.torrmoz.widget.pause-all"
    case toggleLimit = "app.torrmoz.widget.toggle-limit"

    func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(rawValue as CFString), nil, nil, true
        )
    }
}
