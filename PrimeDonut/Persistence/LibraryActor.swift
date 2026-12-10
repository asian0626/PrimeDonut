import Foundation
import SwiftData

public enum LibraryError: Error, LocalizedError, Equatable, Sendable {
    case playlistNotFound
    case trackNotFound
    case entryNotFound
    case readOnlyMirrorPlaylist

    public var errorDescription: String? {
        switch self {
        case .playlistNotFound:
            return "Playlist could not be found."
        case .trackNotFound:
            return "Track could not be found."
        case .entryNotFound:
            return "Playlist entry could not be found."
        case .readOnlyMirrorPlaylist:
            return "Synced platform playlists are read-only mirrors. Duplicate it to edit."
        }
    }
}

public struct HistorySnapshot: Sendable, Identifiable, Equatable {
    public var id: UUID
    public var playedAt: Date
    public var playedSource: MusicPlatform
    public var track: UnifiedTrackSnapshot
}

@ModelActor
public actor LibraryActor {
    @discardableResult
    public func upsertTracks(_ dtos: [RemoteTrackDTO]) throws -> [UUID] {
        var ids: [UUID] = []
        ids.reserveCapacity(dtos.count)
        for dto in dtos {
            let track = try upsertSingleTrack(dto)
            ids.append(track.id)
        }
        try modelContext.save()
        return ids
    }

    @discardableResult
    public func syncMirrorPlaylist(_ dto: RemotePlaylistDTO, tracks: [RemoteTrackDTO]) throws -> UUID {
        let platformRaw = dto.platform.rawValue
        let extID = dto.externalPlaylistID
        let descriptor = FetchDescriptor<UnifiedPlaylist>(
            predicate: #Predicate {
                $0.sourcePlatformRaw == platformRaw && $0.externalPlaylistID == extID
            }
        )
        let playlist: UnifiedPlaylist
        if let existing = try modelContext.fetch(descriptor).first {
            playlist = existing
            playlist.name = dto.name
            playlist.summary = dto.summary
            playlist.coverURLString = dto.coverURLString
            playlist.lastSyncedAt = .now

            for oldEntry in playlist.entries {
                oldEntry.track = nil
                oldEntry.playlist = nil
                modelContext.delete(oldEntry)
            }
            playlist.entries.removeAll()
        } else {
            playlist = UnifiedPlaylist(
                name: dto.name,
                summary: dto.summary,
                sourcePlatform: dto.platform,
                externalPlaylistID: dto.externalPlaylistID,
                coverURLString: dto.coverURLString,
                lastSyncedAt: .now
            )
            modelContext.insert(playlist)
        }

        for (index, trackDTO) in tracks.enumerated() {
            let track = try upsertSingleTrack(trackDTO)
            let entry = PlaylistEntry(sortIndex: index, playlist: playlist, track: track)
            modelContext.insert(entry)
            playlist.entries.append(entry)
        }

        try modelContext.save()
        return playlist.id
    }

    @discardableResult
    public func createCustomPlaylist(name: String, initialTrackIDs: [UUID] = []) throws -> UUID {
        let playlist = UnifiedPlaylist(name: name, sourcePlatform: nil, externalPlaylistID: nil)
        modelContext.insert(playlist)

        for (index, trackID) in initialTrackIDs.enumerated() {
            if let track = try fetchTrackModel(id: trackID) {
                let entry = PlaylistEntry(sortIndex: index, playlist: playlist, track: track)
                modelContext.insert(entry)
                playlist.entries.append(entry)
            }
        }
        try modelContext.save()
        return playlist.id
    }

    @discardableResult
    public func duplicateAsCustomPlaylist(mirrorPlaylistID: UUID, newName: String) throws -> UUID {
        let source = try fetchPlaylistModel(id: mirrorPlaylistID)
        let sortedTracks = source.entries
            .sorted { $0.sortIndex < $1.sortIndex }
            .compactMap(\.track)

        let copy = UnifiedPlaylist(
            name: newName,
            summary: source.summary,
            sourcePlatform: nil,
            externalPlaylistID: nil,
            coverURLString: source.coverURLString
        )
        modelContext.insert(copy)

        for (index, track) in sortedTracks.enumerated() {
            let entry = PlaylistEntry(sortIndex: index, playlist: copy, track: track)
            modelContext.insert(entry)
            copy.entries.append(entry)
        }
        try modelContext.save()
        return copy.id
    }

    public func addTracks(_ trackIDs: [UUID], toCustomPlaylist playlistID: UUID) throws {
        let playlist = try fetchPlaylistModel(id: playlistID)
        guard !playlist.isMirror else {
            throw LibraryError.readOnlyMirrorPlaylist
        }

        var nextIndex = (playlist.entries.map(\.sortIndex).max() ?? -1) + 1
        for trackID in trackIDs {
            let track = try fetchTrackModel(id: trackID)
            guard let track else { throw LibraryError.trackNotFound }
            let entry = PlaylistEntry(sortIndex: nextIndex, playlist: playlist, track: track)
            modelContext.insert(entry)
            playlist.entries.append(entry)
            nextIndex += 1
        }
        try modelContext.save()
    }

    public func removeEntry(_ entryID: UUID, fromCustomPlaylist playlistID: UUID) throws {
        let playlist = try fetchPlaylistModel(id: playlistID)
        guard !playlist.isMirror else {
            throw LibraryError.readOnlyMirrorPlaylist
        }
        guard let entry = playlist.entries.first(where: { $0.id == entryID }) else {
            throw LibraryError.entryNotFound
        }
        playlist.entries.removeAll(where: { $0.id == entryID })
        entry.track = nil
        entry.playlist = nil
        modelContext.delete(entry)

        for (idx, remaining) in playlist.entries.sorted(by: { $0.sortIndex < $1.sortIndex }).enumerated() {
            remaining.sortIndex = idx
        }
        try modelContext.save()
    }

    public func deleteCustomPlaylist(playlistID: UUID) throws {
        let playlist = try fetchPlaylistModel(id: playlistID)
        guard !playlist.isMirror else {
            throw LibraryError.readOnlyMirrorPlaylist
        }
        for entry in playlist.entries {
            entry.track = nil
            entry.playlist = nil
            modelContext.delete(entry)
        }
        playlist.entries.removeAll()
        modelContext.delete(playlist)
        try modelContext.save()
    }

    public func moveEntry(
        fromOffsets sourceOffsets: IndexSet,
        toOffset destination: Int,
        inCustomPlaylist playlistID: UUID
    ) throws {
        let playlist = try fetchPlaylistModel(id: playlistID)
        guard !playlist.isMirror else {
            throw LibraryError.readOnlyMirrorPlaylist
        }
        var ordered = playlist.entries.sorted { $0.sortIndex < $1.sortIndex }
        ordered.move(fromOffsets: sourceOffsets, toOffset: destination)
        for (idx, entry) in ordered.enumerated() {
            entry.sortIndex = idx
        }
        try modelContext.save()
    }

    @discardableResult
    public func toggleFavorite(trackID: UUID) throws -> Bool {
        guard let track = try fetchTrackModel(id: trackID) else {
            throw LibraryError.trackNotFound
        }
        track.isFavorite.toggle()
        try modelContext.save()
        return track.isFavorite
    }

    public func attachBinding(
        _ binding: TrackSourceBinding,
        toTrack trackID: UUID,
        setOverride: Bool
    ) throws {
        guard let track = try fetchTrackModel(id: trackID) else {
            throw LibraryError.trackNotFound
        }
        var current = track.bindings
        if let idx = current.firstIndex(where: { $0.platform == binding.platform }) {
            current[idx] = binding
        } else {
            current.append(binding)
        }
        track.bindings = current
        if setOverride {
            track.preferredOverrideSourceRaw = binding.platform.rawValue
        }
        try modelContext.save()
    }

    public func clearOverrideSource(for trackID: UUID) throws {
        guard let track = try fetchTrackModel(id: trackID) else {
            throw LibraryError.trackNotFound
        }
        track.preferredOverrideSourceRaw = nil
        try modelContext.save()
    }

    public func recordPlayback(trackID: UUID, playedSource: MusicPlatform) throws {
        guard let track = try fetchTrackModel(id: trackID) else {
            throw LibraryError.trackNotFound
        }
        track.playCount += 1
        track.lastPlayedAt = .now
        let item = PlaybackHistoryItem(playedAt: .now, playedSource: playedSource, track: track)
        modelContext.insert(item)
        try modelContext.save()
    }

    public func fetchAllTrackSnapshots() throws -> [UnifiedTrackSnapshot] {
        let descriptor = FetchDescriptor<UnifiedTrack>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        return try modelContext.fetch(descriptor).map { $0.toSnapshot() }
    }

    public func fetchTrackSnapshot(trackID: UUID) throws -> UnifiedTrackSnapshot? {
        try fetchTrackModel(id: trackID)?.toSnapshot()
    }

    public func fetchPlaylistTrackSnapshots(playlistID: UUID) throws -> [UnifiedTrackSnapshot] {
        let playlist = try fetchPlaylistModel(id: playlistID)
        return playlist.entries
            .sorted { $0.sortIndex < $1.sortIndex }
            .compactMap { $0.track?.toSnapshot() }
    }

    public func fetchPlaylistEntryIDs(playlistID: UUID) throws -> [UUID] {
        let playlist = try fetchPlaylistModel(id: playlistID)
        return playlist.entries
            .sorted { $0.sortIndex < $1.sortIndex }
            .map(\.id)
    }

    public func isMirrorPlaylist(playlistID: UUID) throws -> Bool {
        try fetchPlaylistModel(id: playlistID).isMirror
    }

    public func fetchRecentHistory(limit: Int = 50) throws -> [HistorySnapshot] {
        var descriptor = FetchDescriptor<PlaybackHistoryItem>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).compactMap { item in
            guard let track = item.track else { return nil }
            return HistorySnapshot(
                id: item.id,
                playedAt: item.playedAt,
                playedSource: item.playedSource,
                track: track.toSnapshot()
            )
        }
    }

    private func upsertSingleTrack(_ dto: RemoteTrackDTO) throws -> UnifiedTrack {
        let sourceRaw = dto.platform.rawValue
        let extID = dto.externalTrackID
        let descriptor = FetchDescriptor<UnifiedTrack>(
            predicate: #Predicate {
                $0.primarySourceRaw == sourceRaw && $0.externalTrackID == extID
            }
        )
        let primaryBinding = TrackSourceBinding(
            platform: dto.platform,
            externalTrackID: dto.externalTrackID,
            streamURLString: dto.streamURLString,
            isrc: dto.isrc,
            durationSeconds: dto.durationSeconds,
            confidence: 1.0
        )

        if let existing = try modelContext.fetch(descriptor).first {
            existing.title = dto.title
            existing.artist = dto.artist
            if !dto.album.isEmpty { existing.album = dto.album }
            if dto.durationSeconds > 0 { existing.durationSeconds = dto.durationSeconds }
            if let isrc = dto.isrc, !isrc.isEmpty { existing.isrc = isrc }
            if let art = dto.artworkURLString, !art.isEmpty { existing.artworkURLString = art }
            var currentBindings = existing.bindings
            if let idx = currentBindings.firstIndex(where: { $0.platform == dto.platform }) {
                currentBindings[idx] = primaryBinding
            } else {
                currentBindings.append(primaryBinding)
            }
            existing.bindings = currentBindings
            return existing
        } else {
            let track = UnifiedTrack(
                externalTrackID: dto.externalTrackID,
                title: dto.title,
                artist: dto.artist,
                album: dto.album,
                durationSeconds: dto.durationSeconds,
                isrc: dto.isrc,
                artworkURLString: dto.artworkURLString,
                primarySource: dto.platform,
                bindings: [primaryBinding]
            )
            modelContext.insert(track)
            return track
        }
    }

    private func fetchTrackModel(id: UUID) throws -> UnifiedTrack? {
        let descriptor = FetchDescriptor<UnifiedTrack>(predicate: #Predicate { $0.id == id })
        return try modelContext.fetch(descriptor).first
    }

    private func fetchPlaylistModel(id: UUID) throws -> UnifiedPlaylist {
        let descriptor = FetchDescriptor<UnifiedPlaylist>(predicate: #Predicate { $0.id == id })
        guard let playlist = try modelContext.fetch(descriptor).first else {
            throw LibraryError.playlistNotFound
        }
        return playlist
    }
}
