import SwiftUI
import SwiftData

struct PlaylistDetailView: View {
    @Environment(AppDependencies.self) private var deps
    let playlist: UnifiedPlaylist
    let onOpenPlayer: () -> Void

    @Query(filter: #Predicate<UnifiedPlaylist> { $0.sourcePlatformRaw == nil })
    private var customPlaylists: [UnifiedPlaylist]

    private var sortedEntries: [PlaylistEntry] {
        playlist.entries.sorted { $0.sortIndex < $1.sortIndex }
    }

    private var trackSnapshots: [UnifiedTrackSnapshot] {
        sortedEntries.compactMap { $0.track?.toSnapshot() }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Button {
                        if let first = trackSnapshots.first {
                            Task {
                                await deps.coordinator.play(track: first, inQueue: trackSnapshots)
                                onOpenPlayer()
                            }
                        }
                    } label: {
                        Label(deps.l10n.localized("library.playAll"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(deps.configStore.theme.resolvedAccentColor)
                    .buttonBorderShape(.capsule)

                    if playlist.isMirror {
                        Button {
                            Task {
                                _ = try? await deps.libraryActor.duplicateAsCustomPlaylist(
                                    mirrorPlaylistID: playlist.id,
                                    newName: "\(playlist.name) (Mix)"
                                )
                            }
                        } label: {
                            Label(deps.l10n.localized("library.duplicateToCustom"), systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                }
            }

            Section {
                ForEach(sortedEntries) { entry in
                    if let track = entry.track?.toSnapshot() {
                        Button {
                            Task {
                                await deps.coordinator.play(track: track, inQueue: trackSnapshots)
                                onOpenPlayer()
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(track.artist)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(track.primarySource.displayBadgeCode)
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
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
                            if !playlist.isMirror {
                                Button(deps.l10n.localized("common.delete"), role: .destructive) {
                                    Task {
                                        try? await deps.libraryActor.removeEntry(entry.id, fromCustomPlaylist: playlist.id)
                                    }
                                }
                            }
                        }
                    }
                }
                .onMove { offsets, destination in
                    guard !playlist.isMirror else { return }
                    Task {
                        try? await deps.libraryActor.moveEntry(
                            fromOffsets: offsets,
                            toOffset: destination,
                            inCustomPlaylist: playlist.id
                        )
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(GlobalWallpaperBackground())
        .navigationTitle(playlist.name)
        #if os(iOS)
        .toolbar {
            if !playlist.isMirror {
                EditButton()
            }
        }
        #endif
    }
}
