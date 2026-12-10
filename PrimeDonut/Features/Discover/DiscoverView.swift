import SwiftUI
import SwiftData

struct DiscoverView: View {
    @Environment(AppDependencies.self) private var deps

    @State private var selectedPlatform: MusicPlatform = .youtubeMusic
    @State private var dailyTracks: [UnifiedTrackSnapshot] = []
    @State private var recommendedPlaylists: [RemotePlaylistDTO] = []
    @State private var playlistSearchQuery = ""
    @State private var activeCollection: RemoteTrackCollectionKind?
    @State private var errorMessage: String?
    @State private var isLoading = false

    let onOpenPlayer: () -> Void

    private var switchablePlatforms: [MusicPlatform] {
        // Platform priority (user decision 2026-12-10), same order as
        // playback: YouTube Music -> Spotify -> Apple Music -> NetEase.
        [.youtubeMusic, .spotify, .appleMusic, .netease, .local]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    headerView

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .beansCard(cornerRadius: 16)
                    }

                    heroSection
                    chartsSection
                    playlistsSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 100)
            }
            .background(GlobalWallpaperBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $activeCollection) { kind in
                RemoteTrackListView(kind: kind, onOpenPlayer: onOpenPlayer)
            }
            .refreshable {
                await loadPlatformContent()
            }
            .task(id: selectedPlatform) {
                await loadPlatformContent()
            }
            .prismPre26MiniPlayerInset {
                MiniPlayerBar(onTapOpenPlayer: onOpenPlayer)
            }
        }
    }

    // MARK: - Header ("推薦 長按這裡可切換平台")

    private var headerView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Menu {
                ForEach(switchablePlatforms) { platform in
                    Button {
                        selectedPlatform = platform
                    } label: {
                        Label(
                            localizedPlatformName(platform, l10n: deps.l10n),
                            systemImage: selectedPlatform == platform ? "checkmark" : "music.note"
                        )
                    }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(deps.l10n.localized("discover.title"))
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.primary)

                    Text(deps.l10n.localized("discover.longPressSwitch"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .contextMenu {
                ForEach(switchablePlatforms) { platform in
                    Button(localizedPlatformName(platform, l10n: deps.l10n)) {
                        selectedPlatform = platform
                    }
                }
            }

            Spacer()

            HStack(spacing: 5) {
                BeansPlatformIconBadge(platform: selectedPlatform, size: 18)
                Text(localizedPlatformName(selectedPlatform, l10n: deps.l10n))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .beansCard(cornerRadius: 14)
        }
        .padding(.top, 6)
    }

    // MARK: - Hero Carousel ("每日推薦" / "私人漫遊" / "心動模式")

    private var heroSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(deps.l10n.localized("discover.title"))
                .font(.title3.bold())
                .foregroundStyle(.primary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    // Card 1: 每日推薦
                    Button {
                        activeCollection = .dailyRecommend(selectedPlatform)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            heroDailyBackdrop
                                .frame(width: 168, height: 168)
                                .clipped()

                            LinearGradient(
                                colors: [Color.black.opacity(0.05), Color.black.opacity(0.84)],
                                startPoint: .top,
                                endPoint: .bottom
                            )

                            VStack(alignment: .leading) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(7)
                                    .background(Color.black.opacity(0.45), in: Circle())
                                Spacer()
                                Text(deps.l10n.localized("discover.hero.daily"))
                                    .font(.headline.bold())
                                    .foregroundStyle(.white)
                                Text(deps.l10n.localized("discover.hero.dailySubtitle"))
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.78))
                            }
                            .padding(14)
                        }
                        .frame(width: 168, height: 168)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.30), radius: 16, y: 8)
                    }
                    .buttonStyle(.plain)

                    // Card 2: 私人漫遊
                    Button {
                        Task { await startPersonalRoaming() }
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(
                                colors: [Color(red: 0.25, green: 0.34, blue: 0.65), Color(red: 0.31, green: 0.22, blue: 0.62)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )

                            Image(systemName: "dot.radiowaves.right")
                                .font(.system(size: 48, weight: .bold))
                                .foregroundStyle(.white.opacity(0.22))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                                .offset(x: 24, y: -12)

                            VStack(alignment: .leading) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(7)
                                    .background(Color.white.opacity(0.2), in: Circle())
                                Spacer()
                                Text(deps.l10n.localized("discover.hero.fm"))
                                    .font(.headline.bold())
                                    .foregroundStyle(.white)
                                Text(deps.l10n.localized("discover.hero.fmSubtitle"))
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .padding(14)
                        }
                        .frame(width: 168, height: 168)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.30), radius: 16, y: 8)
                    }
                    .buttonStyle(.plain)

                    // Card 3: 心動模式
                    Button {
                        Task { await startHeartMode() }
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(
                                colors: [Color(red: 0.88, green: 0.22, blue: 0.34), Color(red: 0.56, green: 0.11, blue: 0.26)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )

                            Image(systemName: "heart.fill")
                                .font(.system(size: 52))
                                .foregroundStyle(.white.opacity(0.2))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                                .offset(x: 26, y: -12)

                            VStack(alignment: .leading) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(7)
                                    .background(Color.white.opacity(0.2), in: Circle())
                                Spacer()
                                Text(deps.l10n.localized("discover.hero.heart"))
                                    .font(.headline.bold())
                                    .foregroundStyle(.white)
                                Text(deps.l10n.localized("discover.hero.heartSubtitle"))
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .padding(14)
                        }
                        .frame(width: 168, height: 168)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.30), radius: 16, y: 8)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var heroDailyBackdrop: some View {
        if let artURL = dailyTracks.first?.artworkURLString, let url = URL(string: artURL) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    fallbackDailyGradient
                }
            }
        } else {
            fallbackDailyGradient
        }
    }

    private var fallbackDailyGradient: some View {
        LinearGradient(
            colors: [Color(red: 0.36, green: 0.14, blue: 0.54), Color(red: 0.12, green: 0.11, blue: 0.18)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Charts Carousel ("排行榜")

    private var chartsSection: some View {
        let charts: [(id: String, key: String, colors: [Color])] = [
            ("19723756", "discover.chart.soar", [Color(red: 0.31, green: 0.25, blue: 0.62), Color(red: 0.16, green: 0.16, blue: 0.31)]),
            ("3779629", "discover.chart.new", [Color(red: 0.08, green: 0.66, blue: 0.36), Color(red: 0.06, green: 0.34, blue: 0.26)]),
            ("2884035", "discover.chart.origin", [Color(red: 0.22, green: 0.64, blue: 0.85), Color(red: 0.14, green: 0.35, blue: 0.49)]),
            ("3778678", "discover.chart.hot", [Color(red: 0.90, green: 0.33, blue: 0.25), Color(red: 0.52, green: 0.14, blue: 0.18)])
        ]

        return VStack(alignment: .leading, spacing: 12) {
            Text(deps.l10n.localized("discover.charts"))
                .font(.title3.bold())
                .foregroundStyle(.primary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(charts, id: \.id) { chart in
                        Button {
                            activeCollection = .neteaseChart(id: chart.id, titleKey: chart.key)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack {
                                    LinearGradient(colors: chart.colors, startPoint: .topLeading, endPoint: .bottomTrailing)

                                    HStack(spacing: 4) {
                                        ForEach([0.45, 0.72, 0.95, 0.60, 0.82, 0.50], id: \.self) { h in
                                            Capsule()
                                                .fill(Color.white.opacity(0.16))
                                                .frame(width: 6, height: 64 * h)
                                        }
                                    }
                                    .offset(x: 16)

                                    Text(deps.l10n.localized(chart.key))
                                        .font(.title3.bold())
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                .frame(width: 124, height: 124)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .shadow(color: .black.opacity(0.28), radius: 12, y: 6)

                                Text(deps.l10n.localized(chart.key))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            .frame(width: 124)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Recommended Playlists ("推薦歌單" + Search bar + 2-col Grid)

    private var playlistsSection: some View {
        let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

        return VStack(alignment: .leading, spacing: 14) {
            Text(deps.l10n.localized("discover.playlists"))
                .font(.title3.bold())
                .foregroundStyle(.primary)

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField(
                    deps.l10n.localized("discover.searchPlaylistsPlaceholder"),
                    text: $playlistSearchQuery
                )
                .foregroundStyle(.primary)
                .submitLabel(.search)
                .onSubmit {
                    Task { await searchRecommendedPlaylists() }
                }

                Button {
                    Task { await searchRecommendedPlaylists() }
                } label: {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 28, height: 28)
                        .background(deps.configStore.theme.resolvedAccentColor, in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .beansCard(cornerRadius: 20)

            if isLoading && recommendedPlaylists.isEmpty {
                ProgressView()
                    .tint(deps.configStore.theme.resolvedAccentColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(recommendedPlaylists, id: \.externalPlaylistID) { playlist in
                        Button {
                            activeCollection = .playlist(playlist)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                GeometryReader { geo in
                                    BeansCoverImage(
                                        urlString: playlist.coverURLString,
                                        fallbackCode: playlist.platform.displayBadgeCode,
                                        size: geo.size.width,
                                        cornerRadius: 18
                                    )
                                }
                                .aspectRatio(1, contentMode: .fit)

                                Text(playlist.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Actions & Data Loading

    private func loadPlatformContent() async {
        isLoading = true
        errorMessage = nil
        do {
            switch selectedPlatform {
            case .netease:
                async let recTracks = deps.neteaseProvider.fetchDailyRecommendations()
                async let recPlaylists = deps.neteaseProvider.fetchRecommendedPlaylists(limit: 12)
                let (tracksDTO, playlistsDTO) = try await (recTracks, recPlaylists)
                dailyTracks = try await upsertAndFetchSnapshots(tracksDTO)
                recommendedPlaylists = playlistsDTO

            case .youtubeMusic:
                async let trending = deps.youtubeMusicProvider.fetchTrendingTracks(limit: 20)
                async let playlistsDTO = deps.youtubeMusicProvider.fetchRecommendedPlaylists(limit: 12)
                let (t, p) = try await (trending, playlistsDTO)
                dailyTracks = try await upsertAndFetchSnapshots(t)
                recommendedPlaylists = p

            case .spotify:
                async let recs = deps.spotifyProvider.fetchRecommendations(limit: 20)
                async let playlistsDTO = deps.spotifyProvider.searchPlaylists(query: "Today's Top Hits", limit: 12)
                let (t, p) = try await (recs, playlistsDTO)
                dailyTracks = try await upsertAndFetchSnapshots(t)
                recommendedPlaylists = p

            case .appleMusic:
                async let search = deps.appleMusicProvider.searchTracks(query: "Top", limit: 20)
                async let pl = deps.appleMusicProvider.fetchPlaylists()
                let (t, p) = try await (search, pl)
                dailyTracks = try await upsertAndFetchSnapshots(t)
                recommendedPlaylists = p

            case .local:
                let dtos = await deps.localProvider.loadDemoTracks() + (await deps.localProvider.loadImportedTracks())
                dailyTracks = try await upsertAndFetchSnapshots(dtos)
                recommendedPlaylists = try await deps.localProvider.fetchPlaylists()
            }
        } catch {
            // Keep screen interactive using local demo mix on offline/unconfigured platforms
            let demoDTOs = await deps.localProvider.loadDemoTracks()
            if dailyTracks.isEmpty, !demoDTOs.isEmpty {
                dailyTracks = (try? await upsertAndFetchSnapshots(demoDTOs)) ?? []
            }
            if recommendedPlaylists.isEmpty {
                recommendedPlaylists = (try? await deps.localProvider.fetchPlaylists()) ?? []
            }
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func searchRecommendedPlaylists() async {
        do {
            switch selectedPlatform {
            case .netease:
                recommendedPlaylists = try await deps.neteaseProvider.searchPlaylists(query: playlistSearchQuery, limit: 16)
            case .spotify:
                recommendedPlaylists = try await deps.spotifyProvider.searchPlaylists(query: playlistSearchQuery, limit: 16)
            case .youtubeMusic:
                recommendedPlaylists = try await deps.youtubeMusicProvider.fetchRecommendedPlaylists(limit: 12)
            case .appleMusic:
                recommendedPlaylists = try await deps.appleMusicProvider.fetchPlaylists()
            case .local:
                recommendedPlaylists = try await deps.localProvider.fetchPlaylists()
            }
        } catch {
            deps.showToast(error.localizedDescription)
        }
    }

    private func startPersonalRoaming() async {
        do {
            let dtos: [RemoteTrackDTO]
            switch selectedPlatform {
            case .netease:
                dtos = try await deps.neteaseProvider.fetchPersonalFM()
            default:
                if !dailyTracks.isEmpty {
                    let shuffled = dailyTracks.shuffled()
                    if let first = shuffled.first {
                        await deps.coordinator.play(track: first, inQueue: shuffled)
                        onOpenPlayer()
                    }
                    return
                }
                dtos = await deps.localProvider.loadDemoTracks()
            }
            let snapshots = try await upsertAndFetchSnapshots(dtos)
            if let first = snapshots.first {
                await deps.coordinator.play(track: first, inQueue: snapshots)
                onOpenPlayer()
            }
        } catch {
            deps.showToast(error.localizedDescription)
        }
    }

    private func startHeartMode() async {
        let all = (try? await deps.libraryActor.fetchAllTrackSnapshots()) ?? []
        let favorites = all.filter(\.isFavorite)
        let pool = (favorites.isEmpty ? (dailyTracks.isEmpty ? all : dailyTracks) : favorites).shuffled()
        guard let first = pool.first else {
            deps.showToast(deps.l10n.localized("search.empty"))
            return
        }
        await deps.coordinator.play(track: first, inQueue: pool)
        onOpenPlayer()
    }

    private func upsertAndFetchSnapshots(_ dtos: [RemoteTrackDTO]) async throws -> [UnifiedTrackSnapshot] {
        let ids = try await deps.libraryActor.upsertTracks(dtos)
        var loaded: [UnifiedTrackSnapshot] = []
        for id in ids {
            if let snap = try await deps.libraryActor.fetchTrackSnapshot(trackID: id) {
                loaded.append(snap)
            }
        }
        return loaded
    }
}

extension RemoteTrackCollectionKind: Hashable {
    static func == (lhs: RemoteTrackCollectionKind, rhs: RemoteTrackCollectionKind) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
