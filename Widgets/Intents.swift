import AppIntents
import WidgetKit

/// "Пауза всех" in the large widget. Runs without opening the app window (PRD US4).
struct PauseAllIntent: AppIntent {
    static let title: LocalizedStringResource = "Пауза всех"
    static let description = IntentDescription("Ставит на паузу все загрузки или продолжает их.")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        WidgetCommand.pauseAll.post()
        // Give the app a moment to apply it and write a fresh snapshot before the widget redraws.
        try? await Task.sleep(for: .milliseconds(600))
        return .result()
    }
}

/// "Лимит" in the large widget: same state as the button in the window (PRD US4).
struct ToggleLimitIntent: AppIntent {
    static let title: LocalizedStringResource = "Лимит скорости"
    static let description = IntentDescription("Включает или выключает лимит скорости.")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        // Show the new state right away; the app confirms it with its next snapshot.
        if var snapshot = AppGroup.read() {
            snapshot.limitEnabled.toggle()
            AppGroup.write(snapshot)
        }
        WidgetCommand.toggleLimit.post()
        try? await Task.sleep(for: .milliseconds(600))
        return .result()
    }
}
