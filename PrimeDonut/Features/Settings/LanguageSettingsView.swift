import SwiftUI

struct LanguageSettingsView: View {
    @Environment(AppDependencies.self) private var deps

    var body: some View {
        List {
            ForEach(AppLanguage.allCases) { lang in
                Button {
                    deps.setLanguage(lang)
                } label: {
                    HStack {
                        Text(label(for: lang))
                            .foregroundStyle(.primary)
                        Spacer()
                        if deps.l10n.selectedLanguage == lang {
                            Image(systemName: "checkmark")
                                .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                        }
                    }
                }
            }
        }
        .navigationTitle(deps.l10n.localized("settings.language.title"))
    }

    private func label(for language: AppLanguage) -> String {
        switch language {
        case .system: return deps.l10n.localized("settings.language.system")
        case .zhHant: return "繁體中文"
        case .zhHans: return "简体中文"
        case .en: return "English"
        case .ja: return "日本語"
        }
    }
}
