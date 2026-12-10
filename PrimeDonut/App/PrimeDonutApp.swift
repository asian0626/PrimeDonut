import SwiftUI
import SwiftData

@main
struct PrimeDonutApp: App {
    @State private var dependencies = AppDependencies()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(dependencies)
                .environment(\.locale, dependencies.l10n.effectiveLocale)
                .tint(dependencies.configStore.theme.resolvedAccentColor)
                .preferredColorScheme(mappedColorScheme(dependencies.configStore.theme.appearanceMode))
                .task {
                    await dependencies.bootstrapInitialContent()
                }
                .onOpenURL { url in
                    Task { await dependencies.handleIncomingURL(url) }
                }
        }
        .modelContainer(dependencies.modelContainer)
    }

    private func mappedColorScheme(_ mode: AppearanceMode) -> ColorScheme? {
        switch mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
