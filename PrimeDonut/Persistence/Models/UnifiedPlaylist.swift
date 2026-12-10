import Foundation
import SwiftData

@Model
public final class UnifiedPlaylist {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var summary: String?
    public var sourcePlatformRaw: String?
    public var externalPlaylistID: String?
    public var coverURLString: String?
    public var lastSyncedAt: Date?
    public var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.playlist)
    public var entries: [PlaylistEntry] = []

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String? = nil,
        sourcePlatform: MusicPlatform? = nil,
        externalPlaylistID: String? = nil,
        coverURLString: String? = nil,
        lastSyncedAt: Date? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.sourcePlatformRaw = sourcePlatform?.rawValue
        self.externalPlaylistID = externalPlaylistID
        self.coverURLString = coverURLString
        self.lastSyncedAt = lastSyncedAt
        self.createdAt = createdAt
    }

    public var isMirror: Bool {
        sourcePlatformRaw != nil
    }

    public var sourcePlatform: MusicPlatform? {
        sourcePlatformRaw.flatMap(MusicPlatform.init(rawValue:))
    }
}
