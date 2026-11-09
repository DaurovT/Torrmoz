import SwiftUI
import TorrentEngine

/// Add window (PRD P2; design: AddTorrent, AddStates). Enter adds, Esc cancels.
struct AddTorrentView: View {
    @Environment(AppModel.self) private var model
    @Bindable var request: AddRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if request.hasMetadata {
                fileList
            } else {
                waitingForFiles
            }
            HStack(spacing: 12) {
                Text("Сохранить в").foregroundStyle(Palette.sub)
                FolderMenu(folder: $request.folder)
            }
            if request.hasMetadata {
                summary
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Отмена") { model.cancel(request) }
                    .keyboardShortcut(.cancelAction)
                Button("Добавить") { model.confirm(request) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Parts

    private var header: some View {
        let biggest = request.files.max(by: { $0.length < $1.length })?.path
        let kind = TorrentItem.kind(of: biggest ?? request.name)
        let symbol = request.isMagnet && !request.hasMetadata ? "link" : kind.symbol
        let tint = request.isMagnet && !request.hasMetadata ? model.settings.accent.color : kind.tint
        return HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(request.name)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
            }
        }
    }

    private var subtitle: String {
        guard request.hasMetadata else {
            return String(localized: "Magnet-ссылка  ·  размер пока неизвестен")
        }
        let size = Format.size(request.totalBytes)
        let files = request.files.count
        let folders = request.folderCount
        let fileWord = Plural.isRussian ? "\(files) " + Plural.russian(files, "файл", "файла", "файлов") : (files == 1 ? "1 file" : "\(files) files")
        if folders > 0 {
            let folderWord = Plural.isRussian ? "\(folders) " + Plural.russian(folders, "папка", "папки", "папок") : (folders == 1 ? "1 folder" : "\(folders) folders")
            return "\(folderWord), \(fileWord)  ·  \(size)"
        }
        return "\(fileWord)  ·  \(size)"
    }

    private var waitingForFiles: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            Text("Получаем список файлов…").fontWeight(.medium)
            Text("Обычно занимает несколько секунд. Можно не ждать: «Добавить» скачает раздачу целиком, файлы потом можно будет отключить.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.sub)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 260)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border))
    }

    @ViewBuilder
    private var fileList: some View {
        let rows = request.tree()
        let all = Array(request.wanted.indices)
        if request.files.count > 1 {
            HStack {
                Toggle(sources: bindings(for: all), isOn: \.self) {
                    Text("Выбрать все").fontWeight(.medium)
                }
                .toggleStyle(.checkbox)
                Spacer()
                if request.selectedCount > 0 && request.selectedCount < request.files.count {
                    Text("частично").font(.system(size: 12)).foregroundStyle(Palette.sub)
                }
            }
            .padding(.horizontal, 12)
        }
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    FileRowView(request: request, row: row, bindings: bindings(for: row.fileIndices))
                    if row.id != rows.last?.id {
                        Divider().opacity(0.5)
                    }
                }
            }
        }
        .frame(height: min(CGFloat(rows.count) * 37, 254))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var summary: some View {
        let selected = Format.size(request.selectedBytes)
        let free = request.freeBytes.map { Format.size(Double($0)) } ?? "—"
        let base = String(localized: "Выбрано \(request.selectedCount) из \(request.files.count)  ·  \(selected)  ·  свободно \(free)")
        if request.notEnoughSpace, let freeBytes = request.freeBytes {
            let missing = Format.size(Double(request.selectedBytes) - Double(freeBytes))
            Label {
                Text(base + ". " + String(localized: "Не хватает \(missing) — снимите галочки или выберите другую папку."))
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.red)
            .accessibilityAddTraits(.updatesFrequently)
        } else {
            Text(base)
                .font(.system(size: 12))
                .foregroundStyle(Palette.sub)
        }
    }

    private func bindings(for indices: [Int]) -> [Binding<Bool>] {
        indices.map { index in
            Binding(
                get: { request.wanted.indices.contains(index) && request.wanted[index] },
                set: { request.setWanted([index], $0) }
            )
        }
    }
}

private struct FileRowView: View {
    let request: AddRequest
    let row: AddRequest.Row
    let bindings: [Binding<Bool>]

    var body: some View {
        HStack(spacing: 8) {
            if row.isFolder {
                Button {
                    request.toggleExpanded(row.id)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                        .foregroundStyle(Palette.gray)
                        .frame(width: 12)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.isExpanded ? "Свернуть" : "Развернуть")
            } else if request.folderCount > 0 {
                Color.clear.frame(width: 12)
            }
            Toggle(sources: bindings, isOn: \.self) {
                Text(row.name)
                    .fontWeight(row.isFolder ? .semibold : .regular)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            Text(Format.size(row.size))
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Palette.sub)
        }
        .padding(.leading, 12 + CGFloat(row.depth) * 22)
        .padding(.trailing, 12)
        .frame(height: 36)
        .background(row.isFolder ? Palette.chrome.opacity(0.6) : .clear)
    }
}

/// "Сохранить в": recent folders + "Другая папка…" (design: AddStates, panel 4).
struct FolderMenu: View {
    @Environment(AppModel.self) private var model
    @Binding var folder: URL

    var body: some View {
        Menu {
            Section("Недавние") {
                ForEach(model.settings.folderChoices, id: \.self) { url in
                    Button {
                        folder = url
                    } label: {
                        if url.standardizedFileURL == folder.standardizedFileURL {
                            Label(displayName(url), systemImage: "checkmark")
                        } else {
                            Text(displayName(url))
                        }
                        Text(shortPath(url))
                    }
                }
            }
            Divider()
            Button("Другая папка…") { chooseFolder() }
        } label: {
            Label(displayName(folder), systemImage: "folder")
        }
        .fixedSize()
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = String(localized: "Выбрать")
        if panel.runModal() == .OK, let url = panel.url {
            folder = url
        }
    }

    private func displayName(_ url: URL) -> String {
        FileManager.default.displayName(atPath: url.path)
    }

    private func shortPath(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
