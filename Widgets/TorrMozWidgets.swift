import AppIntents
import SwiftUI
import WidgetKit

#if !WIDGET_PREVIEW
@main
#endif
struct TorrMozWidgetBundle: WidgetBundle {
    var body: some Widget {
        TorrMozWidget()
    }
}

struct TorrMozWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TorrMozDownloads", provider: SnapshotProvider()) { entry in
            WidgetRoot(entry: entry)
                .containerBackground(for: .widget) { WidgetColors.background }
        }
        .configurationDisplayName("TorrMoz")
        .description("Загрузки, прогресс и оставшееся время.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// The app is not running (or has not written anything yet).
    var isStale: Bool { date.timeIntervalSince(snapshot.updatedAt) > 180 }
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snapshot = context.isPreview ? WidgetSnapshot.sample : (AppGroup.read() ?? .empty)
        completion(SnapshotEntry(date: .now, snapshot: snapshot))
    }

    /// One entry per minute so "обновлено N мин назад" stays true; the app asks
    /// for a reload whenever something important happens.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = AppGroup.read() ?? .empty
        let now = Date()
        let entries = (0..<15).map { SnapshotEntry(date: now.addingTimeInterval(Double($0) * 60), snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: Look

enum WidgetColors {
    static let background = Color(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let text = Color(light: 0x1D1D1F, dark: 0xECECEF)
    static let sub = Color(light: 0x636368, dark: 0xA3A3AA)
    static let track = Color(light: 0xECECF1, dark: 0x3A3A40)
    static let line = Color(light: 0xECECF1, dark: 0x34343A)
    static let button = Color(light: 0xF1F1F5, dark: 0x2C2C30)
    static let green = Color(light: 0x1B7A36, dark: 0x4CC46E)
    static let red = Color(light: 0xC0291B, dark: 0xFF7262)
    static let gray = Color(light: 0x8E8E93, dark: 0xA3A3AA)

    static func accent(_ name: String) -> Color {
        switch name {
        case "blue": Color(light: 0x0B5FD1, dark: 0x3B82F6)
        case "teal": Color(light: 0x0F766E, dark: 0x2DB3A6)
        case "orange": Color(light: 0xC2410C, dark: 0xF07A3C)
        default: Color(light: 0x4F46E5, dark: 0x8C86FF)
        }
    }

    static func status(_ status: WidgetSnapshot.Status, accent: Color) -> Color {
        switch status {
        case .metadata, .downloading, .checking: accent
        case .paused: gray
        case .seeding, .done: green
        case .error: red
        }
    }
}

struct WidgetRoot: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        switch family {
        case .systemSmall: SmallWidget(entry: entry)
        case .systemMedium: MediumWidget(entry: entry)
        default: LargeWidget(entry: entry)
        }
    }
}

/// "обновлено 2 мин назад" — widgets lag behind, so we say how much.
func updatedText(_ entry: SnapshotEntry) -> String {
    guard entry.snapshot.updatedAt > .distantPast else { return String(localized: "TorrMoz не запущен") }
    let minutes = Int(entry.date.timeIntervalSince(entry.snapshot.updatedAt) / 60)
    if minutes < 1 { return String(localized: "обновлено только что") }
    if minutes > 120 { return String(localized: "TorrMoz не запущен") }
    return String(localized: "обновлено \(minutes) мин назад")
}

// MARK: Small: overall progress and speed

struct SmallWidget: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: SnapshotEntry

    var body: some View {
        let s = entry.snapshot
        let accent = WidgetColors.accent(s.accent)
        let ringColor: Color = s.allDone ? WidgetColors.green : (s.allPaused ? WidgetColors.gray : accent)
        let speed = Format.speedParts(entry.isStale ? 0 : s.downloadSpeed)
        VStack(alignment: .leading) {
            HeaderMark(accent: accent, size: 18)
            Spacer(minLength: 6)
            HStack(spacing: 12) {
                Ring(fraction: s.allDone ? 1 : s.overallProgress, color: ringColor, lineWidth: 5)
                    .frame(width: 56, height: 56)
                    .overlay {
                        Text(centerText(s))
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(speed.number)
                        .font(.system(size: 20, weight: .semibold))
                        .monospacedDigit()
                    Text(speed.unit)
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetColors.sub)
                }
            }
            Spacer(minLength: 6)
            Text(footer(s))
                .font(.system(size: 11))
                .minimumScaleFactor(0.85)
                .foregroundStyle(s.limitEnabled && s.hasUnfinished && mode == .fullColor ? accent : WidgetColors.sub)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func centerText(_ s: WidgetSnapshot) -> String {
        if s.totalCount == 0 { return "—" }
        if s.allDone { return "✓" }
        return Format.percent(s.overallProgress)
    }

    private func footer(_ s: WidgetSnapshot) -> String {
        if s.totalCount == 0 { return String(localized: "Нет загрузок") }
        if s.allDone { return String(localized: "Всё готово") }
        if s.allPaused { return String(localized: "На паузе") }
        if s.limitEnabled {
            return String(localized: "Лимит · \(Format.limit(kilobytesPerSecond: s.limitDownloadKBps))")
        }
        var text = WidgetPlural.downloads(s.downloadingCount)
        if let eta = s.overallETA, !entry.isStale {
            text += "  ·  " + String(localized: "осталось \(Format.duration(eta))")
        }
        return text
    }
}

// MARK: Medium: graph and two active downloads

struct MediumWidget: View {
    let entry: SnapshotEntry

    var body: some View {
        let s = entry.snapshot
        let accent = WidgetColors.accent(s.accent)
        let speed = Format.speedParts(entry.isStale ? 0 : s.downloadSpeed)
        let active = Array(s.items.filter { $0.status != .seeding && $0.status != .done }.prefix(2))
        HStack(spacing: 16) {
            VStack(alignment: .leading) {
                Text("Загрузка")
                    .textCase(.uppercase)
                    .font(.system(size: 11, weight: .semibold))
                    .kerning(0.6)
                    .foregroundStyle(WidgetColors.sub)
                Spacer(minLength: 2)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(speed.number).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                    Text(speed.unit).font(.system(size: 12)).foregroundStyle(WidgetColors.sub)
                }
                Graph(values: s.history, color: accent)
                    .frame(height: 36)
                Spacer(minLength: 2)
                Text("↑ " + Format.speed(entry.isStale ? 0 : s.uploadSpeed))
                    .font(.system(size: 11))
                    .foregroundStyle(WidgetColors.sub)
            }
            .frame(width: 132, alignment: .leading)

            Rectangle().fill(WidgetColors.line).frame(width: 1)

            VStack(alignment: .leading, spacing: 16) {
                if active.isEmpty {
                    Text(s.totalCount == 0 ? "Нет загрузок" : "Всё скачано")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WidgetColors.sub)
                } else {
                    ForEach(active) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.name)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            ProgressBar(fraction: item.progress, color: WidgetColors.status(item.status, accent: accent))
                                .opacity(item.status == .paused ? 0.55 : 1)
                            Text(shortMeta(item))
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(WidgetColors.sub)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func shortMeta(_ item: WidgetSnapshot.Item) -> String {
        var parts = [Format.percent(item.progress)]
        switch item.status {
        case .paused: parts.append(String(localized: "на паузе"))
        case .error: parts.append(String(localized: "ошибка"))
        case .metadata: parts = [String(localized: "получаем список файлов")]
        default: if let eta = item.eta, !entry.isStale { parts.append(Format.duration(eta)) }
        }
        return parts.joined(separator: "  ·  ")
    }
}

// MARK: Large: list and buttons

struct LargeWidget: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: SnapshotEntry

    var body: some View {
        let s = entry.snapshot
        let accent = WidgetColors.accent(s.accent)
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TorrMoz").font(.system(size: 13, weight: .bold))
                    Text(updatedText(entry)).font(.system(size: 11)).foregroundStyle(WidgetColors.sub)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("↓ " + Format.speed(entry.isStale ? 0 : s.downloadSpeed))
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                    Text("↑ " + Format.speed(entry.isStale ? 0 : s.uploadSpeed))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(WidgetColors.sub)
                }
            }
            .padding(.bottom, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(WidgetColors.line).frame(height: 1) }

            if s.items.isEmpty {
                Spacer()
                Text("Нет загрузок")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WidgetColors.sub)
                Spacer()
            } else {
                ForEach(Array(s.items.enumerated()), id: \.element.id) { index, item in
                    LargeRow(item: item, accent: accent, stale: entry.isStale)
                        .overlay(alignment: .bottom) {
                            if index < s.items.count - 1 {
                                Rectangle().fill(WidgetColors.line.opacity(0.7)).frame(height: 1)
                            }
                        }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button(intent: PauseAllIntent()) {
                    Label(s.downloadingCount > 0 || s.items.contains { $0.status == .seeding } ? "Пауза всех" : "Продолжить все",
                          systemImage: s.downloadingCount > 0 ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(WidgetButtonStyle(filled: false, accent: accent))
                .disabled(s.totalCount == 0)

                Button(intent: ToggleLimitIntent()) {
                    Label(s.limitEnabled ? "Лимит включён" : "Лимит", systemImage: "gauge.with.dots.needle.33percent")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(WidgetButtonStyle(filled: s.limitEnabled && mode == .fullColor, accent: accent))
            }
        }
    }
}

struct LargeRow: View {
    let item: WidgetSnapshot.Item
    let accent: Color
    let stale: Bool

    var body: some View {
        let color = WidgetColors.status(item.status, accent: accent)
        let complete = item.status == .done || item.status == .seeding
        HStack(spacing: 12) {
            Ring(fraction: complete ? 1 : item.progress, color: color, lineWidth: 3.5)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(meta).font(.system(size: 11)).foregroundStyle(WidgetColors.sub).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(complete ? String(localized: "Готово") : Format.percent(item.progress))
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(height: 52)
        .opacity(item.status == .paused ? 0.55 : 1)
    }

    private var meta: String {
        switch item.status {
        case .paused: return String(localized: "На паузе")
        case .seeding: return String(localized: "Раздаётся")
        case .done: return String(localized: "Скачано")
        case .error: return String(localized: "Ошибка — откройте TorrMoz")
        case .metadata: return String(localized: "Получаем список файлов…")
        case .checking: return String(localized: "Проверка файлов")
        case .downloading:
            var parts = ["↓ " + Format.speed(stale ? 0 : item.downloadSpeed)]
            if let eta = item.eta, !stale { parts.append(Format.duration(eta)) }
            return parts.joined(separator: "  ·  ")
        }
    }
}

// MARK: Pieces

struct HeaderMark: View {
    let accent: Color
    let size: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.down")
                .font(.system(size: size * 0.5, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.28).fill(accent))
                .widgetAccentable()
            Text("TorrMoz")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WidgetColors.sub)
        }
    }
}

struct Ring: View {
    let fraction: Double
    let color: Color
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(WidgetColors.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(fraction, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .padding(lineWidth / 2)
    }
}

struct ProgressBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(WidgetColors.track)
                Capsule().fill(color).frame(width: max(4, geo.size.width * min(max(fraction, 0), 1)))
                    .widgetAccentable()
            }
        }
        .frame(height: 4)
    }
}

struct Graph: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let peak = max(values.max() ?? 0, 1_000_000) * 1.15
            Path { path in
                guard values.count > 1 else { return }
                for (index, value) in values.enumerated() {
                    let point = CGPoint(
                        x: 2 + CGFloat(index) / CGFloat(values.count - 1) * (geo.size.width - 4),
                        y: geo.size.height - 2 - CGFloat(value / peak) * (geo.size.height - 4)
                    )
                    index == 0 ? path.move(to: point) : path.addLine(to: point)
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .widgetAccentable()
        }
    }
}

struct WidgetButtonStyle: ButtonStyle {
    let filled: Bool
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .labelStyle(.titleAndIcon)
            .frame(height: 36)
            .foregroundStyle(filled ? .white : WidgetColors.text)
            .background(RoundedRectangle(cornerRadius: 10).fill(filled ? accent : WidgetColors.button))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

enum WidgetPlural {
    static func downloads(_ n: Int) -> String {
        if Bundle.main.preferredLocalizations.first?.hasPrefix("ru") ?? true {
            let mod10 = n % 10, mod100 = n % 100
            let word = mod10 == 1 && mod100 != 11 ? "загрузка"
                : (2...4).contains(mod10) && !(12...14).contains(mod100) ? "загрузки" : "загрузок"
            return "\(n) \(word)"
        }
        return n == 1 ? "1 download" : "\(n) downloads"
    }
}

extension WidgetSnapshot {
    static let sample = WidgetSnapshot(
        updatedAt: .now, downloadSpeed: 12_100_000, uploadSpeed: 1_100_000, limitEnabled: false,
        limitDownloadKBps: 1000, limitUploadKBps: 250,
        history: [5, 6, 5.5, 8, 10, 7.5, 6.8, 9, 11, 9.5, 11.2, 12.1].map { $0 * 1_000_000 },
        items: [
            .init(id: 1, name: "ubuntu-24.04.1-desktop-amd64.iso", status: .downloading, progress: 0.64, downloadSpeed: 8_200_000, uploadSpeed: 0, eta: 240),
            .init(id: 2, name: "Big Buck Bunny 4K (2008)", status: .downloading, progress: 0.31, downloadSpeed: 3_900_000, uploadSpeed: 0, eta: 1680),
            .init(id: 3, name: "archlinux-2026.11.01-x86_64.iso", status: .paused, progress: 0.47, downloadSpeed: 0, uploadSpeed: 0, eta: nil),
            .init(id: 4, name: "Fedora-Workstation-Live-41.iso", status: .seeding, progress: 1, downloadSpeed: 0, uploadSpeed: 240_000, eta: nil),
        ],
        totalCount: 4, downloadingCount: 2, pausedCount: 1, completeCount: 1,
        overallProgress: 0.52, overallETA: 1680, accent: "indigo"
    )
}
