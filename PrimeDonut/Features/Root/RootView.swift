import SwiftUI

struct RootView: View {
    @Environment(AppDependencies.self) private var deps
    @State private var selectedTab = 0
    @State private var showFullPlayer = false

    var body: some View {
        TabView(selection: $selectedTab) {
            DiscoverView(onOpenPlayer: { showFullPlayer = true })
                .tabItem {
                    Label(deps.l10n.localized("tab.home"), systemImage: "house.fill")
                }
                .tag(0)

            SearchView(onOpenPlayer: { showFullPlayer = true })
                .tabItem {
                    Label(deps.l10n.localized("tab.search"), systemImage: "magnifyingglass")
                }
                .tag(1)

            LibraryView(onOpenPlayer: { showFullPlayer = true })
                .tabItem {
                    Label(deps.l10n.localized("tab.library"), systemImage: "music.note.list")
                }
                .tag(2)

            ProfileView(onOpenPlayer: { showFullPlayer = true })
                .tabItem {
                    Label(deps.l10n.localized("tab.profile"), systemImage: "person.fill")
                }
                .tag(3)
        }
        .tint(deps.configStore.theme.resolvedAccentColor)
        .prismTabBarMinimize()
        .prismTabBottomAccessory {
            MiniPlayerBar {
                showFullPlayer = true
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showFullPlayer) {
            PlayerView()
        }
        #else
        .sheet(isPresented: $showFullPlayer) {
            PlayerView()
        }
        #endif
    }
}

private extension View {
    /// iOS 26 Liquid Glass tab bar that minimizes while scrolling,
    /// like Apple Music. No-op on earlier systems.
    @ViewBuilder
    func prismTabBarMinimize() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
