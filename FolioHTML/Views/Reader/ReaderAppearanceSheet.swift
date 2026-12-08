import SwiftUI
import HTMLReaderCore

/// Apple Books-inspired typography and theme customization sheet (`Aa`).
struct ReaderAppearanceSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private var prefs: ReadingPreferences {
        appState.preferences
    }

    var body: some View {
        NavigationStack {
            List {
                Section("主题背景") {
                    themeSwatchesRow
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                }

                Section("字号与排版") {
                    fontScaleStepperRow

                    Picker("排版模式", selection: Binding(
                        get: { prefs.layoutMode },
                        set: { mode in appState.updatePreferences { $0.layoutMode = mode } }
                    )) {
                        Text("原版排版").tag(ReaderLayoutMode.original)
                        Text("优雅阅读").tag(ReaderLayoutMode.cleanReader)
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, 4)

                    if prefs.layoutMode == .cleanReader {
                        Picker("正文字体", selection: Binding(
                            get: { prefs.fontFamily },
                            set: { family in appState.updatePreferences { $0.fontFamily = family } }
                        )) {
                            Text("无衬线 (系统)").tag(ReaderFontFamily.sansSerif)
                            Text("衬线 (宋/New York)").tag(ReaderFontFamily.serif)
                            Text("等宽").tag(ReaderFontFamily.monospace)
                        }
                    }
                }

                Section {
                    Toggle(isOn: Binding(
                        get: { prefs.mobileViewportFit },
                        set: { fit in appState.updatePreferences { $0.mobileViewportFit = fit } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自适应屏幕宽度")
                            Text("为桌面端网页补充移动视口并防止图片横向溢出")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { prefs.allowRemoteResources },
                        set: { allow in appState.updatePreferences { $0.allowRemoteResources = allow } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("加载远程网络资源")
                            Text("关闭后将拦截失效外链脚本，离线打开更迅速")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("智能优化")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("外观与排版")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: prefs.theme)
        .sensoryFeedback(.selection, trigger: prefs.fontScalePercentage)
        .sensoryFeedback(.selection, trigger: prefs.layoutMode)
    }

    private var themeSwatchesRow: some View {
        HStack(spacing: 12) {
            themeButton(
                theme: .system,
                label: "自动",
                bgColor: Color(uiColor: .secondarySystemBackground),
                fgColor: .primary
            )
            themeButton(
                theme: .paper,
                label: "纯白",
                bgColor: Color(hex: "#FFFFFF"),
                fgColor: Color(hex: "#1C1C1E")
            )
            themeButton(
                theme: .sepia,
                label: "羊皮纸",
                bgColor: Color(hex: "#F7F1E5"),
                fgColor: Color(hex: "#362E25")
            )
            themeButton(
                theme: .night,
                label: "静夜",
                bgColor: Color(hex: "#141416"),
                fgColor: Color(hex: "#E2E2E6")
            )
        }
    }

    private func themeButton(theme: ReaderTheme, label: String, bgColor: Color, fgColor: Color) -> some View {
        let isSelected = prefs.theme == theme
        return Button {
            appState.updatePreferences { $0.theme = theme }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(bgColor)
                        .frame(height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.accentColor : Color.primary.opacity(0.14),
                                    lineWidth: isSelected ? 2 : 0.8
                                )
                        )

                    if theme == .system {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(fgColor)
                    } else {
                        Text("Aa")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(fgColor)
                    }
                }

                Text(label)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var fontScaleStepperRow: some View {
        HStack(spacing: 12) {
            Button {
                appState.updatePreferences { $0.decreaseFontScale() }
            } label: {
                Text("A−")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(prefs.fontScale <= ReadingPreferences.minFontScale)

            Button {
                appState.updatePreferences { $0.resetFontScale() }
            } label: {
                Text("\(prefs.fontScalePercentage)%")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 64)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重置字号为百分之百")

            Button {
                appState.updatePreferences { $0.increaseFontScale() }
            } label: {
                Text("A+")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(prefs.fontScale >= ReadingPreferences.maxFontScale)
        }
        .padding(.vertical, 2)
    }
}
