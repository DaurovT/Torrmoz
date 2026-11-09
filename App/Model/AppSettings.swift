import Foundation
import Observation
import SwiftUI
import TorrentEngine

/// Accent colors offered in Settings (design: indigo, blue, teal, orange).
enum Accent: String, CaseIterable, Identifiable, Sendable {
    case indigo, blue, teal, orange

    var id: String { rawValue }

    var name: LocalizedStringKey {
        switch self {
        case .indigo: "Индиго"
        case .blue: "Синий"
        case .teal: "Бирюзовый"
        case .orange: "Оранжевый"
        }
    }

    /// Light and dark variants; dark ones are lifted so they read on dark backgrounds.
    var color: Color {
        switch self {
        case .indigo: Color(light: 0x4F46E5, dark: 0x6D66F0)
        case .blue: Color(light: 0x0B5FD1, dark: 0x3B82F6)
        case .teal: Color(light: 0x0F766E, dark: 0x2DB3A6)
        case .orange: Color(light: 0xC2410C, dark: 0xF07A3C)
        }
    }
}

/// User settings (PRD P9). Everything works with the defaults; nothing needs to be opened first.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    var downloadFolder: URL {
        didSet { defaults.set(downloadFolder.path, forKey: Key.downloadFolder) }
    }
    var showAddWindow: Bool {
        didSet { defaults.set(showAddWindow, forKey: Key.showAddWindow) }
    }
    /// MB/s, 1 MB = 1 000 000 bytes.
    var limitDownloadMBps: Double {
        didSet { defaults.set(limitDownloadMBps, forKey: Key.limitDownload) }
    }
    /// kB/s.
    var limitUploadKBps: Int {
        didSet { defaults.set(limitUploadKBps, forKey: Key.limitUpload) }
    }
    var seedAfterDownload: Bool {
        didSet { defaults.set(seedAfterDownload, forKey: Key.seed) }
    }
    var preventSleep: Bool {
        didSet { defaults.set(preventSleep, forKey: Key.preventSleep) }
    }
    var accent: Accent {
        didSet { defaults.set(accent.rawValue, forKey: Key.accent) }
    }
    /// The "Лимит" button state; kept across launches.
    var limitEnabled: Bool {
        didSet { defaults.set(limitEnabled, forKey: Key.limitEnabled) }
    }
    /// Most recent first, at most 5 (PRD P2: recent folders are remembered).
    private(set) var recentFolders: [URL] {
        didSet { defaults.set(recentFolders.map(\.path), forKey: Key.recentFolders) }
    }
    /// Icon in the menu bar (design: Logo board). On by default; hidden from Settings.
    var showMenuBarIcon: Bool {
        didSet { defaults.set(showMenuBarIcon, forKey: Key.menuBarIcon) }
    }
    var askedToBeDefaultApp: Bool {
        didSet { defaults.set(askedToBeDefaultApp, forKey: Key.askedDefaultApp) }
    }

    var speedLimit: SpeedLimit {
        SpeedLimit(
            downloadKBps: max(1, Int((limitDownloadMBps * 1000).rounded())),
            uploadKBps: max(1, limitUploadKBps)
        )
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        downloadFolder = defaults.string(forKey: Key.downloadFolder).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? downloads
        showAddWindow = defaults.object(forKey: Key.showAddWindow) as? Bool ?? true
        limitDownloadMBps = defaults.object(forKey: Key.limitDownload) as? Double ?? 1
        limitUploadKBps = defaults.object(forKey: Key.limitUpload) as? Int ?? 250
        seedAfterDownload = defaults.object(forKey: Key.seed) as? Bool ?? true
        preventSleep = defaults.object(forKey: Key.preventSleep) as? Bool ?? true
        accent = defaults.string(forKey: Key.accent).flatMap(Accent.init(rawValue:)) ?? .indigo
        limitEnabled = defaults.bool(forKey: Key.limitEnabled)
        recentFolders = (defaults.stringArray(forKey: Key.recentFolders) ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
        askedToBeDefaultApp = defaults.bool(forKey: Key.askedDefaultApp)
        showMenuBarIcon = defaults.object(forKey: Key.menuBarIcon) as? Bool ?? true
    }

    func remember(folder: URL) {
        var list = recentFolders.filter { $0.standardizedFileURL != folder.standardizedFileURL }
        list.insert(folder, at: 0)
        recentFolders = Array(list.prefix(5))
    }

    /// Recent folders plus the default one, without duplicates.
    var folderChoices: [URL] {
        var seen = Set<String>()
        return ([downloadFolder] + recentFolders).filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private enum Key {
        static let downloadFolder = "downloadFolder"
        static let showAddWindow = "showAddWindow"
        static let limitDownload = "limitDownloadMBps"
        static let limitUpload = "limitUploadKBps"
        static let seed = "seedAfterDownload"
        static let preventSleep = "preventSleep"
        static let accent = "accent"
        static let limitEnabled = "limitEnabled"
        static let recentFolders = "recentFolders"
        static let askedDefaultApp = "askedToBeDefaultApp"
        static let menuBarIcon = "showMenuBarIcon"
    }
}
