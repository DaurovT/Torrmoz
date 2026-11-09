import AppKit
import IOKit.pwr_mgt
import UniformTypeIdentifiers
import UserNotifications

/// Keeps the Mac awake while something downloads (PRD 9.2, switch in Settings).
/// Only idle *system* sleep is blocked; the display still turns off as usual.
///
/// Separately, it turns off App Nap while torrents are active: macOS throttles timers and
/// networking of apps whose windows are in the background, which cut speed about tenfold.
@MainActor
final class SleepGuard {
    private var assertion: IOPMAssertionID = 0
    private var held = false
    private var activity: NSObjectProtocol?

    func update(busy: Bool) {
        if busy, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "Active torrents"
            )
        } else if !busy, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    func update(keepAwake: Bool) {
        if keepAwake == held { return }
        if keepAwake {
            let reason = String(localized: "TorrMoz загружает файлы") as CFString
            held = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &assertion
            ) == kIOReturnSuccess
        } else {
            IOPMAssertionRelease(assertion)
            held = false
        }
    }
}

/// macOS notifications (PRD P7): download finished, download stopped.
/// Clicking "finished" reveals the file in Finder; clicking an error opens the app.
final class Notifier: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = Notifier()
    private let center = UNUserNotificationCenter.current()
    private let pathKey = "path"

    func activate() {
        center.delegate = self
    }

    /// Asked on the first added download, not at launch (PRD, section 6).
    func requestPermissionIfNeeded() {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            self.center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    func downloadFinished(name: String, size: String, file: URL) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Загрузка завершена")
        content.body = "\(name)  ·  \(size)"
        content.sound = .default
        content.userInfo = [pathKey: file.path]
        post(content)
    }

    func downloadStopped(name: String, reason: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Загрузка остановилась")
        content.body = "\(name): \(reason)"
        content.sound = .default
        post(content)
    }

    private func post(_ content: UNMutableNotificationContent) {
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    // Show banners even while the app is in front.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let path = response.notification.request.content.userInfo[pathKey] as? String
        await MainActor.run {
            if let path, FileManager.default.fileExists(atPath: path) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            } else {
                NSApp.activate()
            }
        }
    }
}

enum DockBadge {
    @MainActor
    static func show(downloading count: Int) {
        let label = count > 0 ? String(count) : nil
        if NSApp.dockTile.badgeLabel != label {
            NSApp.dockTile.badgeLabel = label
        }
    }
}

/// Asks macOS to open magnet links and .torrent files with TorrMoz (PRD P1, first-launch banner).
enum DefaultApp {
    @MainActor
    static var isDefaultForMagnet: Bool {
        guard let url = URL(string: "magnet:?xt=urn:btih:0"),
              let handler = NSWorkspace.shared.urlForApplication(toOpen: url) else { return false }
        return handler.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    @MainActor
    static func makeDefault() async {
        let app = Bundle.main.bundleURL
        try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "magnet")
        try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpen: .torrentFile)
    }
}


extension UTType {
    /// Declared in Info.plist (UTImportedTypeDeclarations).
    static let torrentFile = UTType(importedAs: "org.bittorrent.torrent")
}
