import SwiftUI
import TorrentEngine
import UniformTypeIdentifiers

/// The one window (PRD: "Одно окно, один экран").
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if model.showFirstLaunchBanner {
                FirstLaunchBanner()
            }
            if model.items.isEmpty {
                EmptyStateView(isDropTargeted: isDropTargeted)
            } else {
                SpeedHeader()
                TorrentList()
                Footer()
            }
        }
        .frame(minWidth: 720, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if isDropTargeted && !model.items.isEmpty {
                DropOverlay()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .onPasteCommand(of: [.fileURL, .url, .plainText]) { _ in model.paste() }
        .toolbar { MainToolbar() }
        .sheet(item: Binding(get: { model.addQueue.first }, set: { _ in })) { request in
            AddTorrentView(request: request)
        }
        .alert(
            model.deleteRequest?.title ?? "",
            isPresented: Binding(get: { model.deleteRequest != nil }, set: { if !$0 { model.deleteRequest = nil } }),
            presenting: model.deleteRequest
        ) { request in
            Button("Удалить", role: .destructive) { model.remove(request.ids, withFiles: true) }
            Button("Отмена", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
        .alert(
            model.alertMessage ?? "",
            isPresented: Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        }
        .alert("Не удалось запустить TorrMoz", isPresented: .constant(model.startupError != nil)) {
            Button("Выйти") { NSApp.terminate(nil) }
        } message: {
            Text(model.startupError ?? "")
        }
        .onAppear {
            model.openMainWindow = { openWindow(id: "main") }
        }
    }
}

// MARK: Toolbar

struct MainToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        @Bindable var model = model
        ToolbarItem(placement: .navigation) {
            Picker("Фильтр", selection: $model.filter) {
                ForEach(Filter.allCases) { filter in
                    Text("\(Text(filter.title)) \(model.count(filter))").tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(model.items.isEmpty)
        }
        if #available(macOS 26.0, *) {
            // Pushes the buttons to the right edge, as in the design.
            ToolbarSpacer(.flexible)
        }
        ToolbarItem(placement: .primaryAction) {
            LimitButton()
        }
        if #available(macOS 26.0, *) {
            // The limit gets its own glass capsule; trash and "+" share the next one.
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.requestRemove(model.selection, withFiles: false)
            } label: {
                Label("Удалить выбранные", systemImage: "trash")
            }
            .help("Удалить из списка (⌫). С файлами — ⌥⌘⌫")
            .disabled(model.selection.isEmpty)
            Button {
                model.chooseTorrentFiles()
            } label: {
                Label("Добавить торрент", systemImage: "plus")
            }
            .help("Открыть .torrent (⌘O) или вставить magnet-ссылку (⌘V)")
        }
    }
}

/// "Лимит": one click caps speed to the values from Settings (PRD P6).
struct LimitButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let on = model.settings.limitEnabled
        Button {
            model.toggleLimit()
        } label: {
            Label {
                Text(on ? "Лимит \(Format.limit(kilobytesPerSecond: model.settings.speedLimit.downloadKBps))" : "Без лимита")
            } icon: {
                Image(systemName: "gauge.with.dots.needle.33percent")
            }
            .labelStyle(.titleAndIcon)
        }
        .modifier(LimitLook(isOn: on))
        .help("Ограничить скорость (⌘T)")
        .accessibilityValue(on ? Text("включён") : Text("выключен"))
    }
}

/// macOS 26: a plain toolbar button when off, an accent-filled glass capsule when on.
/// Earlier systems keep the capsule from the design.
private struct LimitLook: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if isOn {
                content.buttonStyle(.glassProminent)
            } else {
                content
            }
        } else {
            content.buttonStyle(LimitButtonStyle(isOn: isOn))
        }
    }
}

private struct LimitButtonStyle: ButtonStyle {
    let isOn: Bool
    @Environment(\.controlActiveState) private var activeState

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(Palette.text))
            .background {
                Capsule().fill(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
            }
            .overlay {
                Capsule().strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Palette.border))
            }
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

// MARK: Speed (PRD P4)

struct SpeedHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let down = Format.speedParts(model.totalDown)
        HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 2) {
                caption("Загрузка")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(down.number)
                        .font(.system(size: 34, weight: .semibold))
                        .kerning(-0.6)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(down.unit)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.sub)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                caption("Отдача")
                Text(Format.speed(model.totalUp))
                    .font(.system(size: 17, weight: .medium))
                    .monospacedDigit()
            }
            .padding(.bottom, 3)
            Spacer(minLength: 20)
            Sparkline(values: model.downHistory)
                .frame(maxWidth: 280)
                .frame(height: 48)
                .accessibilityLabel("График скорости за последнюю минуту")
        }
        .padding(EdgeInsets(top: 20, leading: 24, bottom: 18, trailing: 24))
        .background(Palette.chrome)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .textCase(.uppercase)
            .font(.system(size: 11, weight: .semibold))
            .kerning(0.66)
            .foregroundStyle(Palette.sub)
    }
}

/// Last minute of download speed.
struct Sparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let peak = max(values.max() ?? 0, 1_000_000) * 1.15
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: 4 + CGFloat(index) / CGFloat(max(values.count - 1, 1)) * (geo.size.width - 8),
                    y: geo.size.height - 4 - CGFloat(value / peak) * (geo.size.height - 8)
                )
            }
            ZStack {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                }
                .stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle().fill(.tint).frame(width: 7, height: 7).position(last)
                }
            }
        }
    }
}

// MARK: List (PRD P3)

struct TorrentList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollViewReader { proxy in
            List(selection: $model.selection) {
                ForEach(model.visibleItems) { item in
                    TorrentRow(item: item, highlighted: model.highlighted == item.id)
                        .tag(item.id)
                        .id(item.id)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: TorrentID.self) { ids in
                RowMenu(ids: ids)
            } primaryAction: { ids in
                model.revealInFinder(ids)
            }
            .onDeleteCommand { model.requestRemove(model.selection, withFiles: false) }
            .onKeyPress(.space) {
                model.togglePause(model.selection)
                return .handled
            }
            .onChange(of: model.highlighted) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
            .overlay {
                if model.visibleItems.isEmpty {
                    Text(model.filter == .done ? "Готовых загрузок пока нет" : "Активных загрузок нет")
                        .foregroundStyle(Palette.sub)
                }
            }
        }
    }
}

/// Context menu: same actions for one row or many (design: ContextMenu).
struct RowMenu: View {
    @Environment(AppModel.self) private var model
    let ids: Set<TorrentID>

    var body: some View {
        let chosen = model.items.filter { ids.contains($0.id) }
        let suffix = chosen.count > 1 ? " (\(chosen.count))" : ""
        let anyRunning = chosen.contains { $0.status.isRunning }
        if !chosen.isEmpty {
            Button((anyRunning ? String(localized: "Пауза") : String(localized: "Продолжить")) + suffix) {
                model.togglePause(ids)
            }
            if chosen.contains(where: { $0.status == .error }) {
                Button(String(localized: "Повторить") + suffix) { chosen.filter { $0.status == .error }.forEach { model.retry($0.id) } }
            }
            Button(String(localized: "Показать в Finder") + suffix) { model.revealInFinder(ids) }
            Button((chosen.count > 1 ? String(localized: "Скопировать magnet-ссылки") : String(localized: "Скопировать magnet-ссылку")) + suffix) {
                model.copyMagnetLinks(ids)
            }
            Divider()
            Button(String(localized: "Удалить") + suffix) { model.requestRemove(ids, withFiles: false) }
            Button(String(localized: "Удалить вместе с файлами") + suffix + "…", role: .destructive) {
                model.requestRemove(ids, withFiles: true)
            }
        }
    }
}

struct TorrentRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.backgroundProminence) private var prominence
    let item: TorrentItem
    let highlighted: Bool

    var body: some View {
        let selected = prominence == .increased
        let accent = model.settings.accent.color
        let statusColor = item.status.color(accent: accent)
        HStack(spacing: 14) {
            ProgressRing(
                fraction: item.ring,
                color: selected ? .white : statusColor,
                track: selected ? .white.opacity(0.35) : Palette.track,
                spinning: item.status == .metadata,
                lineWidth: 3
            ) {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected ? .white : Palette.kindIcon)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.detail)
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(selected ? .white.opacity(0.85) : (item.detailIsError ? Palette.red : Palette.sub))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(item.label)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .padding(.horizontal, 9)
                .frame(height: 22)
                .foregroundStyle(selected ? .white : item.status.labelColor(accent: accent))
                .background(Capsule().fill(selected ? .white.opacity(0.2) : statusColor.opacity(item.status == .paused ? 0.1 : 0.09)))

            RowIconButton(symbol: primarySymbol, label: primaryLabel, selected: selected) {
                model.primaryAction(item)
            }
            RowIconButton(symbol: "folder", label: "Показать в Finder", selected: selected) {
                model.revealInFinder([item.id])
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 2)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.15))
            }
        }
        .animation(.easeOut(duration: 0.3), value: highlighted)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name), \(item.label), \(item.detail)")
    }

    private var primarySymbol: String {
        switch item.primaryAction {
        case .pause: "pause.fill"
        case .resume: "play.fill"
        case .retry: "arrow.clockwise"
        }
    }

    private var primaryLabel: LocalizedStringKey {
        switch item.primaryAction {
        case .pause: "Пауза"
        case .resume: "Продолжить"
        case .retry: "Повторить"
        }
    }
}

struct RowIconButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(hover ? Palette.track.opacity(selected ? 0.3 : 1) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? .white : Palette.sub)
        .help(label)
        .accessibilityLabel(label)
        .onHover { hover = $0 }
    }
}

/// Ring progress with an icon inside. `spinning` = unknown size (magnet without file list).
struct ProgressRing<Inner: View>: View {
    let fraction: Double
    let color: Color
    let track: Color
    var spinning = false
    var lineWidth: CGFloat = 3
    @ViewBuilder var inner: () -> Inner
    @State private var angle = 0.0

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            if spinning {
                Circle()
                    .trim(from: 0, to: 0.72)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [8, 5]))
                    .rotationEffect(.degrees(angle - 90))
                    .onAppear {
                        withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { angle = 360 }
                    }
            } else {
                Circle()
                    .trim(from: 0, to: max(0.001, min(fraction, 1)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: fraction)
            }
            inner()
        }
        .padding(lineWidth / 2)
    }
}

// MARK: Footer

struct Footer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        var parts = [Plural.torrents(model.items.count), Plural.downloading(model.downloadingCount)]
        if let free = model.freeSpace {
            parts.append(String(localized: "свободно \(Format.size(Double(free)))"))
        }
        return Text(parts.joined(separator: "  ·  "))
            .font(.system(size: 11))
            .foregroundStyle(Palette.sub)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

// MARK: Empty state and drag & drop

struct EmptyStateView: View {
    @Environment(AppModel.self) private var model
    let isDropTargeted: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(isDropTargeted ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                .frame(width: 56, height: 56)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(isDropTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.1)))
                )
            Text(isDropTargeted ? "Отпустите, чтобы добавить" : "Перетащите сюда .torrent-файл")
                .font(.system(size: 17, weight: .semibold))
            Text("или вставьте magnet-ссылку: ⌘V")
                .foregroundStyle(Palette.sub)
            Button("Выбрать файл…") { model.chooseTorrentFiles() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
        }
        .padding(.vertical, 48)
        .padding(.horizontal, 32)
        .frame(width: 440)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(isDropTargeted ? AnyShapeStyle(.tint.opacity(0.06)) : AnyShapeStyle(.clear))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    isDropTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(Palette.dropZone),
                    style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
        .focusEffectDisabled()
    }
}

struct DropOverlay: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 9)
            .strokeBorder(.tint, lineWidth: 3)
            .background(RoundedRectangle(cornerRadius: 9).fill(.tint.opacity(0.08)))
            .overlay {
                Label("Отпустите, чтобы добавить", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.tint))
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 6)
            }
            .padding(6)
            .allowsHitTesting(false)
    }
}

/// Design: FirstLaunch. Explains the system question before macOS asks it.
struct FirstLaunchBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "link")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 9).fill(.tint))
            VStack(alignment: .leading, spacing: 3) {
                Text("Открывать magnet-ссылки в TorrMoz?")
                    .fontWeight(.semibold)
                Text("Тогда клик по ссылке в браузере сразу начнёт загрузку здесь. Сейчас macOS спросит разрешение — это обычный системный вопрос.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Не сейчас") { model.dismissFirstLaunchBanner() }
                .buttonStyle(.borderless)
            Button("Открывать в TorrMoz") { model.acceptDefaultApp() }
                .buttonStyle(.borderedProminent)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .background(RoundedRectangle(cornerRadius: 12).fill(.tint.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.tint.opacity(0.2)))
        .padding([.horizontal, .top], 16)
        .padding(.bottom, model.items.isEmpty ? 0 : 12)
    }
}
