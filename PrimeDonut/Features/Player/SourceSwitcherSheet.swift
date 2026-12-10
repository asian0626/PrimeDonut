import SwiftUI

struct SourceSwitcherSheet: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss

    let track: UnifiedTrackSnapshot
    @State private var candidates: [TrackSourceBinding] = []
    @State private var isSearching = false

    var body: some View {
        @Bindable var config = deps.configStore
        NavigationStack {
            List {
                Section {
                    Toggle(deps.l10n.localized("player.preferPrimaryEngine"), isOn: $config.preferPrimaryEngine)
                    if config.preferPrimaryEngine {
                        Picker(deps.l10n.localized("settings.audio.preferredPlatform"), selection: Binding(
                            get: { config.preferredPrimaryPlatform ?? .spotify },
                            set: { config.preferredPrimaryPlatform = $0 }
                        )) {
                            Text(deps.l10n.localized("platform.spotify")).tag(MusicPlatform.spotify)
                            Text(deps.l10n.localized("platform.appleMusic")).tag(MusicPlatform.appleMusic)
                            Text(deps.l10n.localized("platform.youtubeMusic")).tag(MusicPlatform.youtubeMusic)
                            Text(deps.l10n.localized("platform.netease")).tag(MusicPlatform.netease)
                            Text(deps.l10n.localized("platform.local")).tag(MusicPlatform.local)
                        }
                    }
                }

                Section(deps.l10n.localized("player.sourceSwitcher.candidates")) {
                    ForEach(mergedBindings) { binding in
                        Button {
                            Task {
                                await deps.coordinator.switchSource(for: track, to: binding)
                                dismiss()
                            }
                        } label: {
                            HStack {
                                Text(binding.platform.displayBadgeCode)
                                    .font(.caption2.bold())
                                    .padding(6)
                                    .background(deps.configStore.theme.resolvedAccentColor.opacity(0.2), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(platformTitle(binding.platform))
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text("\(Int(binding.confidence * 100))% · \(PlayerInteractionHelpers.formattedTimestamp(binding.durationSeconds))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if deps.coordinator.state.activeEnginePlatform == binding.platform {
                                    Text(deps.l10n.localized("player.sourceSwitcher.activeBadge"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                                }
                            }
                        }
                    }

                    Button {
                        Task { await searchAcrossPlatforms() }
                    } label: {
                        HStack {
                            Label(deps.l10n.localized("player.sourceSwitcher.searchCandidates"), systemImage: "magnifyingglass")
                            if isSearching {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSearching)
                }
            }
            .navigationTitle(deps.l10n.localized("player.sourceSwitcher.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(deps.l10n.localized("common.done")) {
                        dismiss()
                    }
                }
            }
            .task {
                if track.bindings.count <= 1 && candidates.isEmpty {
                    await searchAcrossPlatforms()
                }
            }
        }
    }

    private var mergedBindings: [TrackSourceBinding] {
        var map: [MusicPlatform: TrackSourceBinding] = [:]
        for item in track.bindings {
            map[item.platform] = item
        }
        for item in candidates {
            map[item.platform] = item
        }
        return Array(map.values).sorted { $0.confidence > $1.confidence }
    }

    private func searchAcrossPlatforms() async {
        isSearching = true
        defer { isSearching = false }
        candidates = await deps.matcher.searchCandidates(for: track, across: deps.allProviders())
    }

    private func platformTitle(_ platform: MusicPlatform) -> String {
        switch platform {
        case .appleMusic: return deps.l10n.localized("platform.appleMusic")
        case .spotify: return deps.l10n.localized("platform.spotify")
        case .youtubeMusic: return deps.l10n.localized("platform.youtubeMusic")
        case .netease: return deps.l10n.localized("platform.netease")
        case .local: return deps.l10n.localized("platform.local")
        }
    }
}
