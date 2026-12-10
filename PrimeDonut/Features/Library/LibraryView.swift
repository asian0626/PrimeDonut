import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum LibraryPlatformFilter: String, CaseIterable, Identifiable {
    case netease
    case spotify
    case youtubeMusic
    case appleMusic
    case all

    var id: String { rawValue }

    var platform: MusicPlatform? {
        switch self {
        case .netease: return .netease
        case .spotify: return .spotify
        case .youtubeMusic: return .youtubeMusic
        case .appleMusic: return .appleMusic
        case .all: return nil
        }
    }
}

struct LibraryView: View {
    @Environment(AppDependencies.self) private var deps
    @Query(sort: \UnifiedPlaylist.createdAt, order: .reverse) private var playlists: [UnifiedPlaylist]
    @Query(sort: \UnifiedTrack.createdAt, order: .reverse) private var allTracks: [UnifiedTrack]
    @Query(filter: #Predicate<UnifiedTrack> { $0.isFavorite }, sort: \UnifiedTrack.createdAt, order: .reverse)
    private var favoriteTracks: [UnifiedTrack]
    @Query(sort: \PlaybackHistoryItem.playedAt, order: .reverse) private var historyItems: [PlaybackHistoryItem]

    @State private var platformFilter: LibraryPlatformFilter = .netease
    @State private var showAuthSheet = false
    @State private var showCreateSheet = false
    @State private var newPlaylistName = ""
    @State private var showAudioImporter = false
    @State private var sortAlphabetically = false
    @State private var isSyncing = false

    let onOpenPlayer: () -> Void

    private var customPlaylists: [UnifiedPlaylist] {
        let filtered = playlists.filter { !$0.isMirror }
        return sortAlphabetically
            ? filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            : filtered
    }

    private var scopedMirrorPlaylists: [UnifiedPlaylist] {
        let mirrors = playlists.filter(\.isMirror)
        if let target = platformFilter.platform {
            return mirrors.filter { $0.sourcePlatformRaw == target.rawValue }
        }
        return mirrors
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    headerSection
                    remotePlaylistsSection
                    recentPlaybackSection
                    localLibrarySection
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
            .alert(deps.l10n.localized("library.createPlaylist.title"), isPresented: $showCreateSheet) {
                TextField(deps.l10n.localized("library.createPlaylist.name"), text: $newPlaylistName)
                Button(deps.l10n.localized("common.save")) {
                    let trimmed = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    newPlaylistName = ""
                    Task { _ = try? await deps.libraryActor.createCustomPlaylist(name: trimmed, initialTrackIDs: []) }
                }
                Button(deps.l10n.localized("common.cancel"), role: .cancel) {
                    newPlaylistName = ""
                }
            }
            .fileImporter(
                isPresented: $showAudioImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true
            ) { result in
                guard case .success(let urls) = result else { return }
                Task {
                    for url in urls {
                        if let dto = try? await deps.localProvider.importAudioFile(from: url) {
                            _ = try? await deps.libraryActor.upsertTracks([dto])
                        }
                    }
                }
            }
            .prismPre26MiniPlayerInset {
                MiniPlayerBar(onTapOpenPlayer: onOpenPlayer)
            }
        }
    }

    // MARK: - Top Header ("音樂庫 ⌄")

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Menu {
                ForEach(LibraryPlatformFilter.allCases) { option in
                    Button {
                        platformFilter = option
                    } label: {
                        Label(
                            filterPlaylistSubtitle(option),
                            systemImage: platformFilter == option ? "checkmark" : "music.note.list"
                        )
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(deps.l10n.localized("tab.library"))
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            Text(filterPlaylistSubtitle(platformFilter))
                .font(.footnote)
                .foregroundStyle(.secondary)

            Divider()
                .overlay(Color.primary.opacity(0.08))
                .padding(.top, 8)
        }
        .padding(.top, 6)
    }

    // MARK: - My Playlists ("我的歌單")

    private var remotePlaylistsSection: some View {
        let targetPlatform = platformFilter.platform
        let isLoggedIn: Bool = {
            if let targetPlatform { return deps.isPlatformLoggedIn(targetPlatform) }
            return MusicPlatform.allCases.contains(where: { $0 != .local && deps.isPlatformLoggedIn($0) })
        }()

        return VStack(alignment: .leading, spacing: 14) {
            Text(deps.l10n.localized("library.myPlaylists"))
                .font(.title3.bold())
                .foregroundStyle(.primary)

            if !isLoggedIn && scopedMirrorPlaylists.isEmpty {
                Button {
                    showAuthSheet = true
                } label: {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(.secondary)

                        Text(loginPromptText(for: targetPlatform))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 34)
                }
                .buttonStyle(.plain)
            } else if scopedMirrorPlaylists.isEmpty {
                Button {
                    Task { await runOneTapSync() }
                } label: {
                    Text(deps.l10n.localized("library.tapToSync"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .beansCard(cornerRadius: 20)
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(scopedMirrorPlaylists.enumerated()), id: \.element.id) { idx, playlist in
                        NavigationLink {
                            PlaylistDetailView(playlist: playlist, onOpenPlayer: onOpenPlayer)
                        } label: {
                            HStack(spacing: 12) {
                                BeansCoverImage(urlString: playlist.coverURLString, size: 46, cornerRadius: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(playlist.entries.count) \(deps.l10n.localized("playlist.tracksCount"))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)

                        if idx < scopedMirrorPlaylists.count - 1 {
                            Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 72)
                        }
                    }
                }
                .beansCard(cornerRadius: 20)
            }
        }
    }

    // MARK: - Recent Playback ("最近播放" + "查看全部 >")

    private var recentPlaybackSection: some View {
        let recentSnapshots: [UnifiedTrackSnapshot] = {
            var seen = Set<UUID>()
            var items: [UnifiedTrackSnapshot] = []
            for item in historyItems {
                if let track = item.track, !seen.contains(track.id) {
                    seen.insert(track.id)
                    items.append(track.toSnapshot())
                    if items.count == 3 { break }
                }
            }
            if items.isEmpty {
                return Array(allTracks.prefix(3).map { $0.toSnapshot() })
            }
            return items
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(deps.l10n.localized("library.recentHistory"))
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                Spacer()
                if !allTracks.isEmpty || !historyItems.isEmpty {
                    NavigationLink {
                        RecentHistoryFullView(onOpenPlayer: onOpenPlayer)
                    } label: {
                        HStack(spacing: 3) {
                            Text(deps.l10n.localized("library.seeAll"))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
            }

            if !recentSnapshots.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(recentSnapshots.enumerated()), id: \.element.id) { idx, track in
                        BeansTrackRow(track: track) {
                            Task {
                                await deps.coordinator.play(track: track, inQueue: recentSnapshots)
                                onOpenPlayer()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        if idx < recentSnapshots.count - 1 {
                            Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 72)
                        }
                    }
                }
                .beansCard(cornerRadius: 20)
            }
        }
    }

    // MARK: - Local Library ("本地音樂庫" + "+" + "↑↓" + Amber "一鍵同步歌單")

    private var localLibrarySection: some View {
        let localOnlyTracks = allTracks
            .filter { $0.primarySource == .local }
            .map { $0.toSnapshot() }

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(deps.l10n.localized("library.localSection"))
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                Spacer()

                HStack(spacing: 16) {
                    Menu {
                        Button {
                            showCreateSheet = true
                        } label: {
                            Label(deps.l10n.localized("library.newPlaylist"), systemImage: "plus.rectangle.on.folder")
                        }
                        Button {
                            showAudioImporter = true
                        } label: {
                            Label(deps.l10n.localized("library.importLocalAudio"), systemImage: "folder")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                    }

                    Button {
                        sortAlphabetically.toggle()
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                Task { await runOneTapSync() }
            } label: {
                HStack(spacing: 8) {
                    if isSyncing {
                        ProgressView()
                            .tint(.black)
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.subheadline.weight(.bold))
                    }
                    Text(deps.l10n.localized("library.oneTapSync"))
                        .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(deps.configStore.theme.resolvedAccentColor, in: Capsule())
            }
            .buttonStyle(.plain)

            if customPlaylists.isEmpty && favoriteTracks.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(deps.l10n.localized("library.emptyLocalTitle"))
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text(deps.l10n.localized("library.emptyLocalHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary.opacity(0.8))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(customPlaylists.enumerated()), id: \.element.id) { idx, playlist in
                        NavigationLink {
                            PlaylistDetailView(playlist: playlist, onOpenPlayer: onOpenPlayer)
                        } label: {
                            HStack(spacing: 12) {
                                BeansCoverImage(urlString: playlist.coverURLString, size: 46, cornerRadius: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(deps.l10n.localized("library.mixedBadge"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(playlist.entries.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(deps.l10n.localized("common.delete"), role: .destructive) {
                                Task { try? await deps.libraryActor.deleteCustomPlaylist(playlistID: playlist.id) }
                            }
                        }

                        if idx < customPlaylists.count - 1 || !favoriteTracks.isEmpty || !localOnlyTracks.isEmpty {
                            Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 72)
                        }
                    }

                    if !favoriteTracks.isEmpty {
                        let favSnaps = favoriteTracks.map { $0.toSnapshot() }
                        Button {
                            if let first = favSnaps.first {
                                Task {
                                    await deps.coordinator.play(track: first, inQueue: favSnaps)
                                    onOpenPlayer()
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.red.opacity(0.24))
                                    .frame(width: 46, height: 46)
                                    .overlay {
                                        Image(systemName: "heart.fill")
                                            .foregroundStyle(.red)
                                    }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(deps.l10n.localized("library.favorites"))
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text("\(favSnaps.count) \(deps.l10n.localized("playlist.tracksCount"))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "play.fill")
                                    .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .beansCard(cornerRadius: 20)
            }
        }
    }

    // MARK: - Helpers

    private func filterPlaylistSubtitle(_ filter: LibraryPlatformFilter) -> String {
        switch filter {
        case .all:
            return deps.l10n.localized("library.allPlatformPlaylists")
        default:
            if let platform = filter.platform {
                return "\(localizedPlatformName(platform, l10n: deps.l10n)) \(deps.l10n.localized("discover.playlists"))"
            }
            return deps.l10n.localized("library.allPlatformPlaylists")
        }
    }

    private func loginPromptText(for platform: MusicPlatform?) -> String {
        if let platform {
            return "\(deps.l10n.localized("auth.signInToViewPrefix")) \(localizedPlatformName(platform, l10n: deps.l10n)) \(deps.l10n.localized("auth.signInToViewSuffix"))"
        }
        return deps.l10n.localized("profile.loginSubtitle")
    }

    private func runOneTapSync() async {
        let hasAny = MusicPlatform.allCases.contains(where: { $0 != .local && deps.isPlatformLoggedIn($0) })
        guard hasAny else {
            showAuthSheet = true
            return
        }
        isSyncing = true
        await deps.syncAllLoggedInPlaylists()
        isSyncing = false
    }
}

private struct RecentHistoryFullView: View {
    @Environment(AppDependencies.self) private var deps
    @Query(sort: \PlaybackHistoryItem.playedAt, order: .reverse) private var historyItems: [PlaybackHistoryItem]
    @Query(sort: \UnifiedTrack.createdAt, order: .reverse) private var allTracks: [UnifiedTrack]

    let onOpenPlayer: () -> Void

    var body: some View {
        let snapshots: [UnifiedTrackSnapshot] = historyItems.compactMap { $0.track?.toSnapshot() }
        let items = snapshots.isEmpty ? allTracks.map { $0.toSnapshot() } : snapshots

        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, track in
                    BeansTrackRow(track: track, showPlatformBadge: true) {
                        Task {
                            await deps.coordinator.play(track: track, inQueue: items)
                            onOpenPlayer()
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    if idx < items.count - 1 {
                        Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 72)
                    }
                }
            }
            .beansCard(cornerRadius: 20)
            .padding()
            .padding(.bottom, 90)
        }
        .background(GlobalWallpaperBackground())
        .navigationTitle(deps.l10n.localized("library.recentHistory"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
