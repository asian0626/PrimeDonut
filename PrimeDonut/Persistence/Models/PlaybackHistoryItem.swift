import Foundation
import SwiftData

@Model
public final class PlaybackHistoryItem {
    @Attribute(.unique) public var id: UUID
    public var playedAt: Date
    public var playedSourceRaw: String

    @Relationship(deleteRule: .nullify)
    public var track: UnifiedTrack?

    public init(
        id: UUID = UUID(),
        playedAt: Date = .now,
        playedSource: MusicPlatform,
        track: UnifiedTrack? = nil
    ) {
        self.id = id
        self.playedAt = playedAt
        self.playedSourceRaw = playedSource.rawValue
        self.track = track
    }

    public var playedSource: MusicPlatform {
        MusicPlatform(rawValue: playedSourceRaw) ?? .local
    }
}
