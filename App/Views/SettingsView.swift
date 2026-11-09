import SwiftUI

/// One page of settings (PRD P9; design: Settings).
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            LabeledContent("Папка по умолчанию") {
                FolderMenu(folder: $settings.downloadFolder)
            }

            LabeledContent("При добавлении") {
                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Показывать окно добавления", isOn: $settings.showAddWindow)
                    hint("Если выключить, торрент сразу качается в папку по умолчанию")
                }
            }

            LabeledContent("Лимит скорости") {
                VStack(alignment: .leading, spacing: 8) {
                    limitField("Скачивание", value: $settings.limitDownloadMBps, unit: "МБ/с")
                    limitField("Отдача", value: Binding(
                        get: { Double(settings.limitUploadKBps) },
                        set: { settings.limitUploadKBps = max(1, Int($0.rounded())) }
                    ), unit: "КБ/с")
                    hint("Включается кнопкой «Лимит» или ⌘T")
                }
            }

            LabeledContent("Раздача") {
                HStack(alignment: .top, spacing: 10) {
                    Toggle("Раздавать после загрузки", isOn: $settings.seedAfterDownload)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Раздавать после загрузки")
                        hint("Без ограничений, пока вы сами не поставите паузу")
                    }
                }
            }

            LabeledContent("Сон") {
                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Не давать Mac засыпать во время загрузки", isOn: $settings.preventSleep)
                    hint("Действует, только пока что-то качается")
                }
            }

            LabeledContent("Меню-бар") {
                Toggle("Показывать значок TorrMoz в меню-баре", isOn: $settings.showMenuBarIcon)
            }

            LabeledContent("Обновления") {
                UpdatesSection()
            }

            LabeledContent("Акцентный цвет") {
                HStack(spacing: 10) {
                    ForEach(Accent.allCases) { accent in
                        Button {
                            settings.accent = accent
                        } label: {
                            Circle()
                                .fill(accent.color)
                                .frame(width: 22, height: 22)
                                .overlay {
                                    if settings.accent == accent {
                                        Circle().strokeBorder(accent.color, lineWidth: 2).padding(-4)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(accent.name)
                        .accessibilityAddTraits(settings.accent == accent ? .isSelected : [])
                    }
                }
                .padding(4)
            }
        }
        .formStyle(.columns)
        .padding(EdgeInsets(top: 28, leading: 32, bottom: 28, trailing: 32))
        .frame(width: 540)
        .onChange(of: settings.limitDownloadMBps) { model.applyLimit() }
        .onChange(of: settings.limitUploadKBps) { model.applyLimit() }
        .onChange(of: settings.downloadFolder) { _, folder in model.engine?.setDefaultDownloadDirectory(folder) }
    }

    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Palette.sub)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func limitField(_ title: LocalizedStringKey, value: Binding<Double>, unit: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 86, alignment: .leading)
            TextField(title, value: value, format: .number.precision(.fractionLength(0...1)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 56)
            Text(unit).foregroundStyle(Palette.sub)
        }
    }
}

/// "Обновления": version, a button to update from inside the app, automatic checks.
private struct UpdatesSection: View {
    @State private var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button("Проверить обновления…") { updater.checkForUpdates() }
                    .disabled(!updater.isConfigured)
                Text("Версия \(updater.version)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.sub)
            }
            if updater.isConfigured {
                Toggle("Проверять автоматически", isOn: Binding(
                    get: { updater.automaticallyChecks },
                    set: { updater.automaticallyChecks = $0 }
                ))
            } else {
                Text("Обновления работают в публичной версии TorrMoz")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
