import AppKit
import SwiftUI

/// Menu bar icon (design: Logo board, "Значок в меню-баре"): a template image macOS tints
/// for light and dark menu bars. Three states: idle, downloading (ring fills, percent next to it), all paused.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = MenuBarIcon.State(model: model)
        HStack(spacing: 4) {
            Image(nsImage: MenuBarIcon.image(for: state))
            if case .downloading(let fraction) = state {
                Text(Format.percent(fraction)).monospacedDigit()
            }
        }
    }
}

/// The menu that opens from the icon.
struct MenuBarMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Text("↓ \(Format.speed(model.totalDown))   ↑ \(Format.speed(model.totalUp))")
        let active = model.items.filter { !$0.status.isComplete }.prefix(5)
        if !active.isEmpty {
            Divider()
            ForEach(Array(active)) { item in
                Button("\(item.name) — \(item.label)") { showWindow() }
            }
        }
        Divider()
        Button(model.hasRunning ? "Пауза всех" : "Продолжить все") { model.pauseOrResumeAll() }
            .disabled(model.items.isEmpty)
        Toggle("Лимит скорости", isOn: Binding(get: { model.settings.limitEnabled }, set: { _ in model.toggleLimit() }))
        Divider()
        Button("Открыть TorrMoz") { showWindow() }
        Button("Добавить торрент…") {
            NSApp.activate()
            model.chooseTorrentFiles()
        }
        Divider()
        Button("Завершить TorrMoz") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func showWindow() {
        model.bringWindowForward()
    }
}

enum MenuBarIcon {
    enum State: Equatable {
        case idle
        case downloading(Double)
        case paused

        @MainActor
        init(model: AppModel) {
            if model.downloadingCount > 0 {
                self = .downloading(model.overallProgress)
            } else if model.items.contains(where: { $0.status == .paused }) && !model.hasRunning {
                self = .paused
            } else {
                self = .idle
            }
        }
    }

    /// 18 × 18 pt template image drawn from the logo geometry (100-unit grid).
    static func image(for state: State) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let scale = size.width / 100
            let line = 12 * scale
            let center = NSPoint(x: 50 * scale, y: 50 * scale)
            let radius = 34 * scale
            NSColor.black.set()

            func arc(from start: CGFloat, to end: CGFloat, alpha: CGFloat) {
                let path = NSBezierPath()
                path.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
                path.lineWidth = line
                path.lineCapStyle = .round
                NSColor.black.withAlphaComponent(alpha).set()
                path.stroke()
            }
            func stroke(_ points: [NSPoint]) {
                let path = NSBezierPath()
                path.move(to: points[0])
                points.dropFirst().forEach { path.line(to: $0) }
                path.lineWidth = line
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                NSColor.black.set()
                path.stroke()
            }
            // Logo coordinates are y-down; flip them for AppKit.
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * scale, y: (100 - y) * scale) }

            switch state {
            case .paused:
                let circle = NSBezierPath(ovalIn: NSRect(x: (50 - 34) * scale, y: (50 - 34) * scale, width: 68 * scale, height: 68 * scale))
                circle.lineWidth = line
                circle.stroke()
                stroke([p(41, 37), p(41, 63)])
                stroke([p(59, 37), p(59, 63)])
            case .idle:
                // The ring opens at the top, where the arrow comes in (60° … 120°).
                arc(from: 60, to: 120, alpha: 1)
                stroke([p(50, 22), p(50, 58)])
                stroke([p(36, 45), p(50, 59), p(64, 45)])
            case .downloading(let fraction):
                arc(from: 60, to: 120, alpha: 0.3)
                let sweep = 300 * CGFloat(min(max(fraction, 0.02), 1))
                arc(from: 60, to: 60 - sweep, alpha: 1)
                stroke([p(50, 22), p(50, 58)])
                stroke([p(36, 45), p(50, 59), p(64, 45)])
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TorrMoz"
        return image
    }
}
