import Foundation
import SwiftData

public struct RemoteTrackDTO: Sendable, Hashable {
    public var platform: MusicPlatform
    public var externalTrackID: String
    public var title: String
    public var artist: String
    public var album: String
    public var durationSeconds: Double
    public var isrc: String?
    public var artworkURLString: String?
    public var streamURLString: String?

    public init(
        platform: MusicPlatform,
        externalTrackID: String,
        title: String,
        artist: String,
        album: String = "",
        durationSeconds: Double,
        isrc: String? = nil,
        artworkURLString: String? = nil,
        streamURLString: String? = nil
    ) {
        self.platform = platform
        self.externalTrackID = externalTrackID
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.isrc = isrc
        self.artworkURLString = artworkURLString
        self.streamURLString = streamURLString
    }
}

public struct RemotePlaylistDTO: Sendable, Hashable {
    public var platform: MusicPlatform
    public var externalPlaylistID: String
    public var name: String
    public var summary: String?
    public var coverURLString: String?

    public init(
        platform: MusicPlatform,
        externalPlaylistID: String,
        name: String,
        summary: String? = nil,
        coverURLString: String? = nil
    ) {
        self.platform = platform
        self.externalPlaylistID = externalPlaylistID
        self.name = name
        self.summary = summary
        self.coverURLString = coverURLString
    }
}

public struct UnifiedTrackSnapshot: Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var externalTrackID: String
    public var title: String
    public var artist: String
    public var album: String
    public var durationSeconds: Double
    public var isrc: String?
    public var artworkURLString: String?
    public var primarySource: MusicPlatform
    public var preferredOverrideSource: MusicPlatform?
    public var bindings: [TrackSourceBinding]
    public var isFavorite: Bool
    public var playCount: Int

    public init(
        id: UUID,
        externalTrackID: String,
        title: String,
        artist: String,
        album: String,
        durationSeconds: Double,
        isrc: String? = nil,
        artworkURLString: String? = nil,
        primarySource: MusicPlatform,
        preferredOverrideSource: MusicPlatform? = nil,
        bindings: [TrackSourceBinding],
        isFavorite: Bool = false,
        playCount: Int = 0
    ) {
        self.id = id
        self.externalTrackID = externalTrackID
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.isrc = isrc
        self.artworkURLString = artworkURLString
        self.primarySource = primarySource
        self.preferredOverrideSource = preferredOverrideSource
        self.bindings = bindings
        self.isFavorite = isFavorite
        self.playCount = playCount
    }

    public func binding(for platform: MusicPlatform) -> TrackSourceBinding? {
        bindings.first(where: { $0.platform == platform })
    }
}

@Model
public final class UnifiedTrack {
    @Attribute(.unique) public var id: UUID
    public var externalTrackID: String
    public var title: String
    public var artist: String
    public var album: String
    public var durationSeconds: Double
    public var isrc: String?
    public var artworkURLString: String?
    public var primarySourceRaw: String
    public var preferredOverrideSourceRaw: String?
    public var bindingsData: Data
    public var playCount: Int
    public var isFavorite: Bool
    public var lastPlayedAt: Date?
    public var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.track)
    public var playlistEntries: [PlaylistEntry] = []

    @Relationship(deleteRule: .cascade, inverse: \PlaybackHistoryItem.track)
    public var historyItems: [PlaybackHistoryItem] = []

    public init(
        id: UUID = UUID(),
        externalTrackID: String,
        title: String,
        artist: String,
        album: String,
        durationSeconds: Double,
        isrc: String? = nil,
        artworkURLString: String? = nil,
        primarySource: MusicPlatform,
        preferredOverrideSource: MusicPlatform? = nil,
        bindings: [TrackSourceBinding],
        playCount: Int = 0,
        isFavorite: Bool = false,
        lastPlayedAt: Date? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.externalTrackID = externalTrackID
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.isrc = isrc
        self.artworkURLString = artworkURLString
        self.primarySourceRaw = primarySource.rawValue
        self.preferredOverrideSourceRaw = preferredOverrideSource?.rawValue
        self.bindingsData = (try? JSONEncoder().encode(bindings)) ?? Data()
        self.playCount = playCount
        self.isFavorite = isFavorite
        self.lastPlayedAt = lastPlayedAt
        self.createdAt = createdAt
    }

    public var bindings: [TrackSourceBinding] {
        get {
            (try? JSONDecoder().decode([TrackSourceBinding].self, from: bindingsData)) ?? []
        }
        set {
            bindingsData = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }

    public var primarySource: MusicPlatform {
        MusicPlatform(rawValue: primarySourceRaw) ?? .local
    }

    public var preferredOverrideSource: MusicPlatform? {
        preferredOverrideSourceRaw.flatMap(MusicPlatform.init(rawValue:))
    }

    public func toSnapshot() -> UnifiedTrackSnapshot {
        UnifiedTrackSnapshot(
            id: id,
            externalTrackID: externalTrackID,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            isrc: isrc,
            artworkURLString: artworkURLString,
            primarySource: primarySource,
            preferredOverrideSource: preferredOverrideSource,
            bindings: bindings,
            isFavorite: isFavorite,
            playCount: playCount
        )
    }
}
