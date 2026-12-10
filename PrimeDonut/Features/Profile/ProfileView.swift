import SwiftUI

struct ProfileView: View {
    @Environment(AppDependencies.self) private var deps
    @State private var showAuthSheet = false
    @State private var expandCrossMatchCard = false
    @State private var isSyncing = false

    let onOpenPlayer: () -> Void

    private var loggedInPlatforms: [MusicPlatform] {
        [.netease, .spotify, .youtubeMusic, .appleMusic].filter { deps.isPlatformLoggedIn($0) }
    }

    var body: some View {
        @Bindable var config = deps.configStore
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerSection
                    heroLoginCard
                    engineStatusGroupedCard
                    diyNavigationCard
                    crossPlatformMatcherCard(config: $config)
                    backupLanguageCard

                    Text("PrimeDonut · 1.0.0")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 100)
            }
            .background(GlobalWallpaperBackground())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAuthSheet) {
                PlatformAuthSheet()
                    .environment(deps)
            }
            .prismPre26MiniPlayerInset {
                MiniPlayerBar(onTapOpenPlayer: onOpenPlayer)
            }
        }
    }

    // MARK: - Header ("我的" + top-right ⚙️)

    private var headerSection: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(deps.l10n.localized("tab.profile"))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.primary)

                Text(deps.l10n.localized("profile.platformsSubtitle"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            NavigationLink {
                SettingsView(onOpenPlayer: onOpenPlayer)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 42, height: 42)
                    .beansCard(cornerRadius: 21)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 6)
    }

    // MARK: - Hero Login Card ("免登錄 · 點擊登錄" or Connected Profile)

    private var heroLoginCard: some View {
        Button {
            showAuthSheet = true
        } label: {
            HStack(spacing: 14) {
                heroAvatar

                VStack(alignment: .leading, spacing: 4) {
                    Text(heroTitle)
                        .font(.headline.bold())
                        .foregroundStyle(.primary)

                    Text(heroSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .beansCard(cornerRadius: 24)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var heroAvatar: some View {
        if let firstProfile = loggedInPlatforms.compactMap({ deps.connectedProfiles[$0] }).first,
           let urlStr = firstProfile.avatarURLString,
           let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    defaultAvatar
                }
            }
            .frame(width: 54, height: 54)
            .clipShape(Circle())
        } else {
            defaultAvatar
        }
    }

    private var defaultAvatar: some View {
        Circle()
            .fill(Color.primary.opacity(0.06))
            .frame(width: 54, height: 54)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
            }
    }

    private var heroTitle: String {
        if loggedInPlatforms.isEmpty {
            return deps.l10n.localized("profile.guestLoginTitle")
        }
        let names = loggedInPlatforms.compactMap { deps.connectedProfiles[$0]?.nickname ?? localizedPlatformName($0, l10n: deps.l10n) }
        return names.joined(separator: " · ")
    }

    private var heroSubtitle: String {
        if loggedInPlatforms.isEmpty {
            return deps.l10n.localized("profile.loginSubtitle")
        }
        return "\(loggedInPlatforms.count) \(deps.l10n.localized("profile.connectedPlatformsCount"))"
    }

    // MARK: - Grouped Action Cards matching Beans screenshot

    private var engineStatusGroupedCard: some View {
        VStack(spacing: 0) {
            Button {
                showAuthSheet = true
            } label: {
                HStack(spacing: 14) {
                    amberIcon("arrow.up.circle.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(deps.l10n.localized("profile.multiPlatformTitle"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(deps.l10n.localized("profile.multiPlatformSubtitle"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)

            Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 58)

            Button {
                Task {
                    isSyncing = true
                    await deps.syncAllLoggedInPlaylists()
                    isSyncing = false
                }
            } label: {
                HStack(spacing: 14) {
                    amberIcon("checkmark.circle.fill")
                    Text(deps.l10n.localized("profile.syncAllAction"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    if isSyncing {
                        ProgressView().tint(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)
        }
        .beansCard(cornerRadius: 22)
    }

    private var diyNavigationCard: some View {
        NavigationLink {
            ThemeSettingsView()
        } label: {
            HStack(spacing: 14) {
                amberIcon("paintpalette.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(deps.l10n.localized("theme.title"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(deps.l10n.localized("profile.diySubtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .beansCard(cornerRadius: 22)
        }
        .buttonStyle(.plain)
    }

    private func crossPlatformMatcherCard(config: Bindable<ConfigStore>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandCrossMatchCard.toggle()
                }
            } label: {
                HStack(spacing: 14) {
                    amberIcon("heart.circle.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(deps.l10n.localized("player.preferPrimaryEngine"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(deps.l10n.localized("profile.crossMatchSubtitle"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: expandCrossMatchCard ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)

            if expandCrossMatchCard {
                Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 58)
                VStack(spacing: 10) {
                    Toggle(deps.l10n.localized("player.preferPrimaryEngine"), isOn: config.preferPrimaryEngine)
                        .tint(deps.configStore.theme.resolvedAccentColor)
                        .foregroundStyle(.primary)

                    if config.wrappedValue.preferPrimaryEngine {
                        Picker(
                            deps.l10n.localized("settings.audio.preferredPlatform"),
                            selection: Binding(
                                get: { config.wrappedValue.preferredPrimaryPlatform ?? .netease },
                                set: { config.wrappedValue.preferredPrimaryPlatform = $0 }
                            )
                        ) {
                            Text(deps.l10n.localized("platform.netease")).tag(MusicPlatform.netease)
                            Text(deps.l10n.localized("platform.spotify")).tag(MusicPlatform.spotify)
                            Text(deps.l10n.localized("platform.youtubeMusic")).tag(MusicPlatform.youtubeMusic)
                            Text(deps.l10n.localized("platform.appleMusic")).tag(MusicPlatform.appleMusic)
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .beansCard(cornerRadius: 22)
    }

    private var backupLanguageCard: some View {
        NavigationLink {
            SettingsView(onOpenPlayer: onOpenPlayer)
        } label: {
            HStack(spacing: 14) {
                amberIcon("bubble.left.and.exclamationmark.bubble.right.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(deps.l10n.localized("profile.moreSettingsTitle"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(deps.l10n.localized("profile.moreSettingsSubtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .beansCard(cornerRadius: 22)
        }
        .buttonStyle(.plain)
    }

    private func amberIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 26))
            .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
            .frame(width: 30, height: 30)
    }
}
