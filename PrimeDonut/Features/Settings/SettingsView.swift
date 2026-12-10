import SwiftUI

struct SettingsView: View {
    @Environment(AppDependencies.self) private var deps
    let onOpenPlayer: () -> Void

    var body: some View {
        @Bindable var config = deps.configStore
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ThemeSettingsView()
                    } label: {
                        Label(deps.l10n.localized("theme.title"), systemImage: "paintpalette")
                    }

                    NavigationLink {
                        WallpaperLibraryView()
                    } label: {
                        Label(deps.l10n.localized("settings.wallpaper.title"), systemImage: "photo.on.rectangle")
                    }

                    NavigationLink {
                        AccountConnectionsView()
                    } label: {
                        Label(deps.l10n.localized("settings.accounts.title"), systemImage: "person.badge.key")
                    }

                    NavigationLink {
                        LanguageSettingsView()
                    } label: {
                        Label(deps.l10n.localized("settings.language.title"), systemImage: "globe")
                    }

                    NavigationLink {
                        BackupRestoreView()
                    } label: {
                        Label(deps.l10n.localized("settings.backup.title"), systemImage: "externaldrive")
                    }
                }

                Section(deps.l10n.localized("settings.audio.title")) {
                    Toggle(deps.l10n.localized("player.preferPrimaryEngine"), isOn: $config.preferPrimaryEngine)

                    if config.preferPrimaryEngine {
                        Picker(deps.l10n.localized("settings.audio.preferredPlatform"), selection: Binding(
                            get: { config.preferredPrimaryPlatform ?? .appleMusic },
                            set: { config.preferredPrimaryPlatform = $0 }
                        )) {
                            Text(deps.l10n.localized("platform.appleMusic")).tag(MusicPlatform.appleMusic)
                            Text(deps.l10n.localized("platform.spotify")).tag(MusicPlatform.spotify)
                            Text(deps.l10n.localized("platform.youtubeMusic")).tag(MusicPlatform.youtubeMusic)
                            Text(deps.l10n.localized("platform.netease")).tag(MusicPlatform.netease)
                            Text(deps.l10n.localized("platform.local")).tag(MusicPlatform.local)
                        }
                    }

                    Picker(deps.l10n.localized("settings.audio.quality"), selection: $config.audioQuality) {
                        ForEach(AudioQualityTier.allCases) { tier in
                            Text(tier.rawValue.uppercased()).tag(tier)
                        }
                    }
                }

                Section(deps.l10n.localized("settings.guide.title")) {
                    Text(deps.l10n.localized("settings.guide.body"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(GlobalWallpaperBackground())
            .navigationTitle(deps.l10n.localized("settings.title"))
            .prismPre26MiniPlayerInset {
                MiniPlayerBar(onTapOpenPlayer: onOpenPlayer)
            }
        }
    }
}
