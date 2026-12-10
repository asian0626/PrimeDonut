import Foundation

public actor LyricsAggregatorService {
    private let lrclibClient: LRCLIBClient

    public init(lrclibClient: LRCLIBClient = LRCLIBClient()) {
        self.lrclibClient = lrclibClient
    }

    public func loadLyrics(
        for track: UnifiedTrackSnapshot,
        platformLyricsFetcher: @Sendable (UnifiedTrackSnapshot) async -> LyricsDocument?
    ) async -> LyricsDocument {
        if let native = await platformLyricsFetcher(track),
           (!native.lines.isEmpty || native.isInstrumental) {
            return native
        }

        if let fallback = try? await lrclibClient.fetchLyrics(
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration: track.durationSeconds
        ) {
            return fallback
        }

        return LyricsDocument(lines: [], isInstrumental: true, sourceLabel: "")
    }
}
