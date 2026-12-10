import SwiftUI
import UniformTypeIdentifiers

struct ThemeSettingsView: View {
    @Environment(AppDependencies.self) private var deps
    @State private var showFontImporter = false

    var body: some View {
        @Bindable var config = deps.configStore

        Form {
            Section(deps.l10n.localized("settings.appearance.mode")) {
                Picker("", selection: $config.theme.appearanceMode) {
                    Text(deps.l10n.localized("settings.appearance.system")).tag(AppearanceMode.system)
                    Text(deps.l10n.localized("settings.appearance.light")).tag(AppearanceMode.light)
                    Text(deps.l10n.localized("settings.appearance.dark")).tag(AppearanceMode.dark)
                }
                .pickerStyle(.segmented)
            }

            Section(deps.l10n.localized("settings.appearance.accent")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 10) {
                    ForEach(AccentPreset.allCases) { preset in
                        Button {
                            config.theme.useCustomAccentColor = false
                            config.theme.accentPreset = preset
                        } label: {
                            VStack(spacing: 6) {
                                Circle()
                                    .fill(RGBAColor(hex: preset.hexColor).color)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if !config.theme.useCustomAccentColor && config.theme.accentPreset == preset {
                                            Image(systemName: "checkmark")
                                                .font(.caption.bold())
                                                .foregroundStyle(.white)
                                        }
                                    }
                                Text(deps.l10n.localized(preset.localizationKey))
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Toggle(deps.l10n.localized("settings.appearance.customColor"), isOn: $config.theme.useCustomAccentColor)
                if config.theme.useCustomAccentColor {
                    ColorPicker(deps.l10n.localized("settings.appearance.customColor"), selection: Binding(
                        get: { config.theme.customAccentColor.color },
                        set: { newColor in
                            config.theme.customAccentColor = RGBAColor(swiftUIColor: newColor)
                        }
                    ))
                }
            }

            Section(deps.l10n.localized("settings.appearance.surfaceStyle")) {
                Picker(deps.l10n.localized("settings.appearance.surfaceStyle"), selection: $config.theme.surfaceStyle) {
                    Text(deps.l10n.localized("theme.surface.softDefault")).tag(UISurfaceStyle.softDefault)
                    Text(deps.l10n.localized("theme.surface.crystalClear")).tag(UISurfaceStyle.crystalClear)
                    Text(deps.l10n.localized("theme.surface.compactLight")).tag(UISurfaceStyle.compactLight)
                    Text(deps.l10n.localized("theme.surface.outlinedHighlight")).tag(UISurfaceStyle.outlinedHighlight)
                }

                Picker(deps.l10n.localized("settings.appearance.progressStyle"), selection: $config.theme.progressBarStyle) {
                    Text(deps.l10n.localized("theme.progress.shimmer")).tag(ProgressBarStyle.shimmer)
                    Text(deps.l10n.localized("theme.progress.glow")).tag(ProgressBarStyle.glow)
                    Text(deps.l10n.localized("theme.progress.aurora")).tag(ProgressBarStyle.aurora)
                    Text(deps.l10n.localized("theme.progress.wave")).tag(ProgressBarStyle.wave)
                }
            }

            Section(deps.l10n.localized("settings.appearance.ambiencePulse")) {
                Slider(value: $config.theme.ambiencePulseIntensity, in: 0...1)
                Toggle(deps.l10n.localized("settings.appearance.circularCover"), isOn: $config.theme.circularCoverMode)
            }

            Section(deps.l10n.localized("settings.appearance.customFont")) {
                Button(deps.l10n.localized("settings.fonts.import")) {
                    showFontImporter = true
                }
                if !deps.fontManager.importedFontNames.isEmpty {
                    ForEach(deps.fontManager.importedFontNames, id: \.self) { fontName in
                        Button {
                            config.theme.customFontPostScriptName = fontName
                        } label: {
                            HStack {
                                Text(fontName)
                                Spacer()
                                if config.theme.customFontPostScriptName == fontName {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                    Button(deps.l10n.localized("common.reset"), role: .destructive) {
                        config.theme.customFontPostScriptName = nil
                    }
                }
            }
        }
        .navigationTitle(deps.l10n.localized("theme.title"))
        .fileImporter(
            isPresented: $showFontImporter,
            allowedContentTypes: [UTType(filenameExtension: "ttf") ?? .font, UTType(filenameExtension: "otf") ?? .font, .font],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let first = urls.first else { return }
            if let registered = try? deps.fontManager.importFont(from: first) {
                config.theme.customFontPostScriptName = registered
            }
        }
    }
}
