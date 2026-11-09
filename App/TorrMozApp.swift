import AppKit
import SwiftUI
import TorrentEngine

@main
struct TorrMozApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let model = AppModel.shared

    var body: some Scene {
        Window("TorrMoz", id: "main") {
            MainView()
                .environment(model)
                .tint(model.settings.accent.color)
        }
        .defaultSize(width: 1000, height: 640)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { TorrMozCommands(model: model) }

        MenuBarExtra(isInserted: Binding(
            get: { model.settings.showMenuBarIcon },
            set: { model.settings.showMenuBarIcon = $0 }
        )) {
            MenuBarMenu().environment(model)
        } label: {
            MenuBarLabel().environment(model)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .environment(model)
                .tint(model.settings.accent.color)
        }
    }
}

extension AppModel {
    static let shared = AppModel()
}

/// Background mode (PRD 9.2): closing the window keeps downloads going; Dock click brings it back; ⌘Q quits.
final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor private var model: AppModel { .shared }

    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            model.start()
            _ = Updater.shared
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            model.start()
            model.open(urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainActor.assumeIsolated { model.openMainWindow?() }
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { model.shutdown() }
    }
}

/// Menu bar with the PRD shortcuts. Space and ⌫ are handled by the list itself,
/// so they keep working normally in text fields.
struct TorrMozCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Проверить обновления…") { Updater.shared.checkForUpdates() }
                .disabled(!Updater.shared.isConfigured)
        }

        CommandGroup(replacing: .newItem) {
            Button("Открыть торрент…") { model.chooseTorrentFiles() }
                .keyboardShortcut("o")
            Button("Вставить magnet-ссылку") { model.paste() }
        }

        CommandMenu("Торрент") {
            let ids = model.selection
            let none = ids.isEmpty
            Button("Пауза / продолжить") { model.togglePause(ids) }
                .disabled(none)
            Button("Показать в Finder") { model.revealInFinder(ids) }
                .keyboardShortcut("r")
                .disabled(none)
            Button("Скопировать magnet-ссылку") { model.copyMagnetLinks(ids) }
                .disabled(none)
            Divider()
            Button("Удалить из списка") { model.requestRemove(ids, withFiles: false) }
                .disabled(none)
            Button("Удалить вместе с файлами…") { model.requestRemove(ids, withFiles: true) }
                .keyboardShortcut(.delete, modifiers: [.option, .command])
                .disabled(none)
            Divider()
            Button(model.hasRunning ? "Пауза всех" : "Продолжить все") { model.pauseOrResumeAll() }
                .keyboardShortcut("p", modifiers: [.option, .command])
            Toggle("Лимит скорости", isOn: Binding(get: { model.settings.limitEnabled }, set: { _ in model.toggleLimit() }))
                .keyboardShortcut("t")
        }

        CommandGroup(after: .toolbar) {
            ForEach(Filter.allCases) { filter in
                Button(filter.title) { model.filter = filter }
                    .keyboardShortcut(KeyEquivalent(Character("\(filter.rawValue + 1)")))
            }
            Divider()
        }
    }
}
