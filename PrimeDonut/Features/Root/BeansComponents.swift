import SwiftUI

extension View {
    /// Card surface in the Apple-native style: a system material that
    /// adapts to light/dark mode and whatever wallpaper sits behind it,
    /// a hairline separator stroke, and a soft ambient shadow. Replaces
    /// the old flat dark-gray block (2026-12-10 UI upgrade).
    func beansCard(cornerRadius: CGFloat = 22) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
    }
}

struct BeansPlatformIconBadge: View {
    let platform: MusicPlatform?
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(badgeGradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbolName)
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(.white)
            }
    }

    private var symbolName: String {
        switch platform {
        case .netease: return "compact.disc"
        case .spotify: return "dot.radiowaves.left.and.right"
        case .youtubeMusic: return "play.fill"
        case .appleMusic: return "music.note"
        case .local: return "folder.fill"
        case .none: return "square.stack.3d.up.fill"
        }
    }

    private var badgeGradient: LinearGradient {
        switch platform {
        case .netease:
            return LinearGradient(colors: [Color(red: 0.90, green: 0.16, blue: 0.18), Color(red: 0.65, green: 0.05, blue: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .spotify:
            return LinearGradient(colors: [Color(red: 0.11, green: 0.80, blue: 0.36), Color(red: 0.06, green: 0.56, blue: 0.24)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .youtubeMusic:
            return LinearGradient(colors: [Color(red: 0.98, green: 0.12, blue: 0.18), Color(red: 0.72, green: 0.04, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .appleMusic:
            return LinearGradient(colors: [Color(red: 0.99, green: 0.35, blue: 0.42), Color(red: 0.92, green: 0.12, blue: 0.28)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .local:
            return LinearGradient(colors: [Color(red: 0.96, green: 0.62, blue: 0.04), Color(red: 0.78, green: 0.42, blue: 0.02)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .none:
            return LinearGradient(colors: [Color(red: 0.96, green: 0.62, blue: 0.04), Color(red: 0.45, green: 0.25, blue: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

struct BeansCoverImage: View {
    @Environment(AppDependencies.self) private var deps

    let urlString: String?
    var fallbackCode: String = "PD"
    var size: CGFloat = 46
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if let urlString, let url = URL(string: urlString), !url.isFileURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(deps.configStore.theme.resolvedAccentColor.opacity(0.24))
            .overlay {
                if fallbackCode == "PD" {
                    Image(systemName: "music.note")
                        .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                } else {
                    Text(fallbackCode)
                        .font(.caption2.bold())
                        .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                }
            }
    }
}

func formatClockDuration(_ seconds: TimeInterval) -> String {
    guard seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    return String(format: "%d:%02d", total / 60, total % 60)
}

@MainActor
func localizedPlatformName(_ platform: MusicPlatform, l10n: LocalizationManager) -> String {
    switch platform {
    case .appleMusic: return l10n.localized("platform.appleMusic")
    case .spotify: return l10n.localized("platform.spotify")
    case .youtubeMusic: return l10n.localized("platform.youtubeMusic")
    case .netease: return l10n.localized("platform.netease")
    case .local: return l10n.localized("platform.local")
    }
}

struct BeansTrackRow: View {
    @Environment(AppDependencies.self) private var deps

    let track: UnifiedTrackSnapshot
    let showPlatformBadge: Bool
    let onTap: () -> Void

    init(track: UnifiedTrackSnapshot, showPlatformBadge: Bool = false, onTap: @escaping () -> Void) {
        self.track = track
        self.showPlatformBadge = showPlatformBadge
        self.onTap = onTap
    }

    var body: some View {
        let isCurrent = deps.coordinator.state.currentTrackID == track.id
        Button(action: onTap) {
            HStack(spacing: 12) {
                BeansCoverImage(
                    urlString: track.artworkURLString,
                    fallbackCode: track.primarySource.displayBadgeCode,
                    size: 46,
                    cornerRadius: 10
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(isCurrent ? deps.configStore.theme.resolvedAccentColor : .primary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if showPlatformBadge {
                            Text(track.primarySource.displayBadgeCode)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if track.durationSeconds > 0 {
                    Text(formatClockDuration(track.durationSeconds))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct BeansFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 10
    var verticalSpacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rows: [[(size: CGSize, view: LayoutSubview)]] = [[]]
        var currentRowWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].isEmpty ? size.width : currentRowWidth + horizontalSpacing + size.width
            if needed > maxWidth && !rows[rows.count - 1].isEmpty {
                rows.append([(size, subview)])
                currentRowWidth = size.width
            } else {
                rows[rows.count - 1].append((size, subview))
                currentRowWidth = needed
            }
        }

        let totalHeight = rows.enumerated().reduce(CGFloat(0)) { partial, item in
            let rowHeight = item.element.map(\.size.height).max() ?? 0
            return partial + rowHeight + (item.offset > 0 ? verticalSpacing : 0)
        }
        return CGSize(width: proposal.width ?? currentRowWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

enum RemoteTrackCollectionKind: Identifiable {
    case dailyRecommend(MusicPlatform)
    case neteaseChart(id: String, titleKey: String)
    case playlist(RemotePlaylistDTO)

    var id: String {
        switch self {
        case .dailyRecommend(let platform): return "daily-\(platform.rawValue)"
        case .neteaseChart(let id, _): return "chart-\(id)"
        case .playlist(let dto): return "pl-\(dto.platform.rawValue)-\(dto.externalPlaylistID)"
        }
    }
}

struct RemoteTrackListView: View {
    @Environment(AppDependencies.self) private var deps

    let kind: RemoteTrackCollectionKind
    let onOpenPlayer: () -> Void

    @State private var tracks: [UnifiedTrackSnapshot] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerBanner

                if isLoading {
                    ProgressView()
                        .tint(deps.configStore.theme.resolvedAccentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 36)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .beansCard(cornerRadius: 16)
                } else if tracks.isEmpty {
                    ContentUnavailableView(
                        resolvedTitle,
                        systemImage: "music.note.list",
                        description: Text(deps.l10n.localized("search.empty"))
                    )
                    .padding(.top, 30)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                            BeansTrackRow(track: track, showPlatformBadge: true) {
                                Task {
                                    await deps.coordinator.play(track: track, inQueue: tracks)
                                    onOpenPlayer()
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            if idx < tracks.count - 1 {
                                Divider().overlay(Color.primary.opacity(0.08)).padding(.leading, 72)
                            }
                        }
                    }
                    .beansCard(cornerRadius: 20)
                }
            }
            .padding()
            .padding(.bottom, 90)
        }
        .background(GlobalWallpaperBackground())
        .navigationTitle(resolvedTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: kind.id) {
            await loadTracks()
        }
    }

    private var resolvedTitle: String {
        switch kind {
        case .dailyRecommend:
            return deps.l10n.localized("discover.hero.daily")
        case .neteaseChart(_, let titleKey):
            return deps.l10n.localized(titleKey)
        case .playlist(let dto):
            return dto.name
        }
    }

    private var headerBanner: some View {
        HStack(spacing: 12) {
            if case .playlist(let dto) = kind {
                BeansCoverImage(urlString: dto.coverURLString, size: 64, cornerRadius: 14)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(resolvedTitle)
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                Text("\(tracks.count) \(deps.l10n.localized("playlist.tracksCount"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !tracks.isEmpty {
                Button {
                    if let first = tracks.first {
                        Task {
                            await deps.coordinator.play(track: first, inQueue: tracks)
                            onOpenPlayer()
                        }
                    }
                } label: {
                    Label(deps.l10n.localized("playlist.playAll"), systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(deps.configStore.theme.resolvedAccentColor, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .beansCard(cornerRadius: 20)
    }

    private func loadTracks() async {
        isLoading = true
        errorMessage = nil
        do {
            let dtos: [RemoteTrackDTO]
            switch kind {
            case .dailyRecommend(let platform):
                dtos = try await fetchRecommendations(for: platform)
            case .neteaseChart(let id, _):
                dtos = try await deps.neteaseProvider.fetchPlaylistTracks(externalPlaylistID: id)
            case .playlist(let dto):
                dtos = try await fetchPlaylistTracks(dto)
            }
            let ids = try await deps.libraryActor.upsertTracks(dtos)
            var snapshots: [UnifiedTrackSnapshot] = []
            for id in ids {
                if let snap = try await deps.libraryActor.fetchTrackSnapshot(trackID: id) {
                    snapshots.append(snap)
                }
            }
            tracks = snapshots
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func fetchRecommendations(for platform: MusicPlatform) async throws -> [RemoteTrackDTO] {
        switch platform {
        case .netease: return try await deps.neteaseProvider.fetchDailyRecommendations()
        case .youtubeMusic: return try await deps.youtubeMusicProvider.fetchTrendingTracks(limit: 25)
        case .spotify: return try await deps.spotifyProvider.fetchRecommendations(limit: 25)
        case .appleMusic: return try await deps.appleMusicProvider.searchTracks(query: "Top", limit: 25)
        case .local: return await deps.localProvider.loadDemoTracks() + (await deps.localProvider.loadImportedTracks())
        }
    }

    private func fetchPlaylistTracks(_ dto: RemotePlaylistDTO) async throws -> [RemoteTrackDTO] {
        switch dto.platform {
        case .netease: return try await deps.neteaseProvider.fetchPlaylistTracks(externalPlaylistID: dto.externalPlaylistID)
        case .youtubeMusic: return try await deps.youtubeMusicProvider.fetchPlaylistTracks(externalPlaylistID: dto.externalPlaylistID)
        case .spotify: return try await deps.spotifyProvider.fetchPlaylistTracks(externalPlaylistID: dto.externalPlaylistID)
        case .appleMusic: return try await deps.appleMusicProvider.fetchPlaylistTracks(externalPlaylistID: dto.externalPlaylistID)
        case .local: return await deps.localProvider.loadDemoTracks()
        }
    }
}
