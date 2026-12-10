import Foundation

public protocol LyricsProvider: Sendable {
    func fetchLyrics(for track: UnifiedTrackSnapshot) async throws -> LyricsDocument?
}
