import Foundation
import MusicKit

public actor AppleMusicProvider: MusicPlatformProvider {
    public nonisolated let platform: MusicPlatform = .appleMusic

    public init() {}

    public var isAuthenticated: Bool {
        MusicAuthorization.currentStatus == .authorized
    }

    public func requestAuthorization() async -> MusicAuthorization.Status {
        await MusicAuthorization.request()
    }

    public func fetchPlaylists() async throws -> [RemotePlaylistDTO] {
        try ensureAuthorized()
        var request = MusicLibraryRequest<Playlist>()
        request.limit = 50
        let response = try await request.response()
        return response.items.map { playlist in
            RemotePlaylistDTO(
                platform: .appleMusic,
                externalPlaylistID: playlist.id.rawValue,
                name: playlist.name,
                summary: playlist.curatorName,
                coverURLString: playlist.artwork?.url(width: 600, height: 600)?.absoluteString
            )
        }
    }

    public func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO] {
        try ensureAuthorized()
        var request = MusicLibraryRequest<Playlist>()
        request.filter(matching: \.id, equalTo: MusicItemID(externalPlaylistID))
        let response = try await request.response()
        guard let playlist = response.items.first else { return [] }
        let detailed = try await playlist.with([.tracks])
        return (detailed.tracks ?? []).map { Self.mapTrack($0) }
    }

    public func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO] {
        try ensureAuthorized()
        var request = MusicCatalogSearchRequest(term: query, types: [Song.self])
        request.limit = min(max(limit, 1), 25)
        let response = try await request.response()
        return response.songs.map { Self.mapSong($0) }
    }

    public func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL? {
        // MusicKit plays DRM-protected catalog/library items natively via ApplicationMusicPlayer.
        nil
    }

    public func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument? {
        nil
    }

    private func ensureAuthorized() throws {
        #if targetEnvironment(simulator)
        if MusicAuthorization.currentStatus != .authorized {
            throw PlatformProviderError.simulatorUnsupported(.appleMusic)
        }
        #else
        if MusicAuthorization.currentStatus != .authorized {
            throw PlatformProviderError.notAuthenticated(.appleMusic)
        }
        #endif
    }

    private static func mapTrack(_ track: Track) -> RemoteTrackDTO {
        switch track {
        case .song(let song):
            return mapSong(song)
        default:
            return RemoteTrackDTO(
                platform: .appleMusic,
                externalTrackID: track.id.rawValue,
                title: track.title,
                artist: track.artistName,
                album: track.albumTitle ?? "",
                durationSeconds: track.duration ?? 0,
                isrc: track.isrc,
                artworkURLString: track.artwork?.url(width: 600, height: 600)?.absoluteString
            )
        }
    }

    private static func mapSong(_ song: Song) -> RemoteTrackDTO {
        RemoteTrackDTO(
            platform: .appleMusic,
            externalTrackID: song.id.rawValue,
            title: song.title,
            artist: song.artistName,
            album: song.albumTitle ?? "",
            durationSeconds: song.duration ?? 0,
            isrc: song.isrc,
            artworkURLString: song.artwork?.url(width: 600, height: 600)?.absoluteString
        )
    }
}
