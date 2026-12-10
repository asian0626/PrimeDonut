import SwiftUI
import SwiftData

enum SearchPlatformScope: String, CaseIterable, Identifiable {
    case netease
    case youtubeMusic
    case spotify
    case appleMusic
    case local
    case all

    var id: String { rawValue }

    var platform: MusicPlatform? {
        switch self {
        case .netease: return .netease
        case .youtubeMusic: return .youtubeMusic
        case .spotify: return .spotify
        case .appleMusic: return .appleMusic
        case .local: return .local
        case .all: return nil
        }
    }
}

struct SearchView: View {
    @Environment(AppDependencies.self) private var deps
    @Query(filter: #Predicate<UnifiedPlaylist> { $0.sourcePlatformRaw == nil })
    private var customPlaylists: [UnifiedPlaylist]

    @State private var query = ""
    @State private var selectedScope: SearchPlatformScope = .netease
    @State private var hotKeywords: [String] = []
    @State private var results: [UnifiedTrackSnapshot] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    let onOpenPlayer: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerRow
                    searchBarPill

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 4)
                    }

                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && results.isEmpty {
                        hotSearchGrid
                    } else if isSearching && results.isEmpty {
                        ProgressView()
                            .tint(deps.configStore.theme.resolvedAccentColor)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if results.isEmpty {
                        ContentUnavailableView(
                            deps.l10n.localized("tab.search"),
                            systemImage: "magnifyingglass",
                            description: Text(deps.l10n.localized("search.empty"))
                        )
                        .padding(.top, 36)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { idx, track in
                                BeansTrackRow(track: track, showPlatformBadge: selectedScope == .all) {
                                    Task {
                                        await deps.coordinator.play(track: track, inQueue: results)
                                        onOpenPlayer()
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contextMenu {
                                    trackContextMenu(track)
                                }

                                if idx < results.count - 1 {
                                    Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 72)
                                }
                            }
                        }
                        .beansCard(cornerRadius: 20)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 100)
            }
            .background(GlobalWallpaperBackground())
            .toolbar(.hidden, for: .navigationBar)
            .task(id: selectedScope) {
                await loadHotKeywords()
            }
            .prismPre26MiniPlayerInset {
                MiniPlayerBar(onTapOpenPlayer: onOpenPlayer)
            }
        }
    }

    // MARK: - Top Header ("搜索" + "[ 🎵 網易雲音樂 ⌄ ]")

    private var headerRow: some View {
        HStack {
            Text(deps.l10n.localized("tab.search"))
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.primary)

            Spacer()

            Menu {
                ForEach(SearchPlatformScope.allCases) { scope in
                    Button {
                        selectedScope = scope
                        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Task { await performSearch() }
                        }
                    } label: {
                        HStack {
                            Text(scopeTitle(scope))
                            if selectedScope == scope {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    BeansPlatformIconBadge(platform: selectedScope.platform, size: 22)
                    Text(scopeTitle(selectedScope))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .beansCard(cornerRadius: 20)
            }
        }
        .padding(.top, 6)
    }

    // MARK: - Search Pill with Amber "搜索" Button

    private var searchBarPill: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField(deps.l10n.localized("search.placeholder"), text: $query)
                .foregroundStyle(.primary)
                .submitLabel(.search)
                .onSubmit {
                    Task { await performSearch() }
                }
                .onChange(of: query) { _, newValue in
                    if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        results = []
                        errorMessage = nil
                    }
                }

            if !query.isEmpty {
                Button {
                    query = ""
                    results = []
                    errorMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button {
                Task { await performSearch() }
            } label: {
                Text(deps.l10n.localized("tab.search"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .beansCard(cornerRadius: 24)
    }

    // MARK: - Ranks 1–10 Hot Search Chips

    private var hotSearchGrid: some View {
        BeansFlowLayout(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(Array(hotKeywords.prefix(10).enumerated()), id: \.offset) { idx, word in
                let rank = idx + 1
                Button {
                    query = word
                    Task { await performSearch() }
                } label: {
                    HStack(spacing: 8) {
                        hotRankBadge(rank)
                        Text(word)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .beansCard(cornerRadius: 20)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func hotRankBadge(_ rank: Int) -> some View {
        switch rank {
        case 1:
            Circle()
                .fill(LinearGradient(colors: [Color.orange, Color.red], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 24, height: 24)
                .overlay {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                }
        case 2:
            Circle()
                .fill(LinearGradient(colors: [Color.yellow, Color.orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 24, height: 24)
                .overlay {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                }
        case 3:
            Circle()
                .fill(LinearGradient(colors: [Color.cyan, Color.blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 24, height: 24)
                .overlay {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                }
        default:
            Text("\(rank)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 16)
        }
    }

    @ViewBuilder
    private func trackContextMenu(_ track: UnifiedTrackSnapshot) -> some View {
        Button {
            Task { await deps.coordinator.toggleFavorite(trackID: track.id) }
        } label: {
            Label(
                deps.l10n.localized(track.isFavorite ? "library.unfavorite" : "library.favorite"),
                systemImage: track.isFavorite ? "heart.slash" : "heart"
            )
        }
        if !customPlaylists.isEmpty {
            Menu(deps.l10n.localized("library.addToMixed")) {
                ForEach(customPlaylists) { custom in
                    Button(custom.name) {
                        Task {
                            try? await deps.libraryActor.addTracks([track.id], toCustomPlaylist: custom.id)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func scopeTitle(_ scope: SearchPlatformScope) -> String {
        switch scope {
        case .all: return deps.l10n.localized("search.scope.all")
        case .netease: return deps.l10n.localized("platform.netease")
        case .youtubeMusic: return deps.l10n.localized("platform.youtubeMusic")
        case .spotify: return deps.l10n.localized("platform.spotify")
        case .appleMusic: return deps.l10n.localized("platform.appleMusic")
        case .local: return deps.l10n.localized("platform.local")
        }
    }

    private func loadHotKeywords() async {
        let fallback = [
            "G.E.M. 鄧紫棋", "周杰倫", "Yoasobi", "Vaundy", "NewJeans",
            "Aimer", "林俊傑", "Taylor Swift", "Billie Eilish", "告五人"
        ]
        do {
            switch selectedScope {
            case .netease, .all:
                let list = try await deps.neteaseProvider.fetchHotSearchKeywords()
                hotKeywords = list.isEmpty ? fallback : list
            case .youtubeMusic:
                let list = try await deps.youtubeMusicProvider.fetchHotSearchKeywords()
                hotKeywords = list.isEmpty ? fallback : list
            default:
                hotKeywords = fallback
            }
        } catch {
            hotKeywords = fallback
        }
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            return
        }
        isSearching = true
        errorMessage = nil

        do {
            let dtos: [RemoteTrackDTO]
            switch selectedScope {
            case .netease:
                dtos = try await deps.neteaseProvider.searchTracks(query: trimmed, limit: 25)
            case .youtubeMusic:
                dtos = try await deps.youtubeMusicProvider.searchTracks(query: trimmed, limit: 20)
            case .spotify:
                dtos = try await deps.spotifyProvider.searchTracks(query: trimmed, limit: 20)
            case .appleMusic:
                dtos = try await deps.appleMusicProvider.searchTracks(query: trimmed, limit: 20)
            case .local:
                dtos = try await deps.localProvider.searchTracks(query: trimmed, limit: 20)
            case .all:
                dtos = await searchAllPlatformsParallel(query: trimmed)
            }
            let ids = try await deps.libraryActor.upsertTracks(dtos)
            var loaded: [UnifiedTrackSnapshot] = []
            for id in ids {
                if let snap = try await deps.libraryActor.fetchTrackSnapshot(trackID: id) {
                    loaded.append(snap)
                }
            }
            results = loaded
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }

    private func searchAllPlatformsParallel(query: String) async -> [RemoteTrackDTO] {
        let providers = deps.allProviders()
        return await withTaskGroup(of: [RemoteTrackDTO].self) { group in
            for provider in providers {
                group.addTask {
                    (try? await provider.searchTracks(query: query, limit: 8)) ?? []
                }
            }
            var combined: [RemoteTrackDTO] = []
            for await batch in group {
                combined.append(contentsOf: batch)
            }
            return combined
        }
    }
}
