import Foundation
import SwiftData

@Model
public final class PlaylistEntry {
    @Attribute(.unique) public var id: UUID
    public var sortIndex: Int
    public var addedAt: Date

    @Relationship(deleteRule: .nullify)
    public var playlist: UnifiedPlaylist?

    @Relationship(deleteRule: .nullify)
    public var track: UnifiedTrack?

    public init(
        id: UUID = UUID(),
        sortIndex: Int,
        addedAt: Date = .now,
        playlist: UnifiedPlaylist? = nil,
        track: UnifiedTrack? = nil
    ) {
        self.id = id
        self.sortIndex = sortIndex
        self.addedAt = addedAt
        self.playlist = playlist
        self.track = track
    }
}
