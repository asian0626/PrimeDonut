import SwiftUI

struct LyricsSettingsSheet: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var config = deps.configStore
        NavigationStack {
            Form {
                Section {
                    Toggle(deps.l10n.localized("lyrics.translation"), isOn: $config.lyricsStyle.showTranslation)
                    Toggle(deps.l10n.localized("lyrics.style.keepCustomColors"), isOn: $config.lyricsStyle.keepCustomColors)
                    if config.lyricsStyle.keepCustomColors {
                        ColorPicker(deps.l10n.localized("lyrics.style.activeColor"), selection: colorBinding($config.lyricsStyle.activeLineColor))
                        ColorPicker(deps.l10n.localized("lyrics.style.inactiveColor"), selection: colorBinding($config.lyricsStyle.inactiveLineColor))
                        ColorPicker(deps.l10n.localized("lyrics.style.glowColor"), selection: colorBinding($config.lyricsStyle.glowColor))
                    }
                }

                Section(deps.l10n.localized("lyrics.style.gradient")) {
                    Picker(deps.l10n.localized("lyrics.style.gradient"), selection: $config.lyricsStyle.gradientPreset) {
                        ForEach(LyricsGradientPreset.allCases) { preset in
                            Text(preset.rawValue.capitalized).tag(preset)
                        }
                    }

                    if config.lyricsStyle.gradientPreset == .custom {
                        ColorPicker(deps.l10n.localized("lyrics.style.gradientStart"), selection: colorBinding($config.lyricsStyle.gradientStartColor))
                        ColorPicker(deps.l10n.localized("lyrics.style.gradientEnd"), selection: colorBinding($config.lyricsStyle.gradientEndColor))
                    }

                    VStack(alignment: .leading) {
                        Text(deps.l10n.localized("lyrics.style.glow"))
                        Slider(value: $config.lyricsStyle.glowIntensity, in: 0...1)
                    }

                    Stepper(
                        "\(deps.l10n.localized("lyrics.style.blur")): \(config.lyricsStyle.blurStartDistance)",
                        value: $config.lyricsStyle.blurStartDistance,
                        in: 0...4
                    )
                    Slider(value: $config.lyricsStyle.blurStrength, in: 0...10)
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("\(deps.l10n.localized("lyrics.style.tiltX")): \(Int(config.lyricsStyle.pitchDegrees))°")
                        Slider(value: $config.lyricsStyle.pitchDegrees, in: -35...35, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("\(deps.l10n.localized("lyrics.style.tiltY")): \(Int(config.lyricsStyle.yawDegrees))°")
                        Slider(value: $config.lyricsStyle.yawDegrees, in: -35...35, step: 1)
                    }
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("\(deps.l10n.localized("lyrics.style.fontSize")): \(Int(config.lyricsStyle.fontSize))")
                        Slider(value: $config.lyricsStyle.fontSize, in: 14...40, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("\(deps.l10n.localized("lyrics.style.activeScale")): \(String(format: "%.2fx", config.lyricsStyle.activeScale))")
                        Slider(value: $config.lyricsStyle.activeScale, in: 1.0...1.35, step: 0.02)
                    }
                    VStack(alignment: .leading) {
                        Text("\(deps.l10n.localized("lyrics.style.lineSpacing")): \(Int(config.lyricsStyle.lineSpacing))")
                        Slider(value: $config.lyricsStyle.lineSpacing, in: 4...40, step: 1)
                    }
                    Picker(deps.l10n.localized("lyrics.style.alignment"), selection: $config.lyricsStyle.alignment) {
                        Text(deps.l10n.localized("lyrics.style.alignCenter")).tag(LyricsAlignmentOption.center)
                        Text(deps.l10n.localized("lyrics.style.alignLeading")).tag(LyricsAlignmentOption.leading)
                    }
                    VStack(alignment: .leading) {
                        Text(deps.l10n.localized("lyrics.style.horizontalOffset"))
                        Slider(value: $config.lyricsStyle.horizontalOffset, in: -60...60)
                    }
                    VStack(alignment: .leading) {
                        Text(deps.l10n.localized("lyrics.style.verticalGravity"))
                        Slider(value: $config.lyricsStyle.verticalGravity, in: 0.2...0.7)
                    }
                }
            }
            .navigationTitle(deps.l10n.localized("lyrics.style.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(deps.l10n.localized("common.done")) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func colorBinding(_ target: Binding<RGBAColor>) -> Binding<Color> {
        Binding(
            get: { target.wrappedValue.color },
            set: { newColor in
                target.wrappedValue = RGBAColor(swiftUIColor: newColor)
            }
        )
    }
}
