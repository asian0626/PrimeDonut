import SwiftUI

struct OnboardingFlowView: View {
    @Environment(AppDependencies.self) private var deps
    @State private var page = 0

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                onboardingPage(
                    icon: "sparkles",
                    title: deps.l10n.localized("onboarding.welcome.title"),
                    subtitle: deps.l10n.localized("onboarding.welcome.subtitle")
                )
                .tag(0)

                onboardingPage(
                    icon: "paintpalette",
                    title: deps.l10n.localized("onboarding.diy.title"),
                    subtitle: deps.l10n.localized("onboarding.diy.subtitle")
                )
                .tag(1)

                onboardingPage(
                    icon: "square.stack.3d.up",
                    title: deps.l10n.localized("onboarding.platforms.title"),
                    subtitle: deps.l10n.localized("onboarding.platforms.subtitle")
                )
                .tag(2)

                VStack(spacing: 16) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 56))
                        .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                    Text(deps.l10n.localized("onboarding.disclaimer.title"))
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(deps.l10n.localized("onboarding.disclaimer.body"))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    Button(deps.l10n.localized("onboarding.continue")) {
                        deps.configStore.hasCompletedOnboarding = true
                    }
                    .prismGlassButton(prominent: true, tint: deps.configStore.theme.resolvedAccentColor)
                    .padding(.top, 12)
                }
                .padding()
                .tag(3)
            }
            #if os(iOS)
            .tabViewStyle(.page(indexDisplayMode: .always))
            #endif
        }
        .background(GlobalWallpaperBackground())
    }

    private func onboardingPage(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: icon)
                .font(.system(size: 60))
                .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
            Text(title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .padding()
    }
}
