import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct CrossPlatformMatcherTests {
    private actor StubProvider: MusicPlatformProvider {
        let platform: MusicPlatform
        let isAuthenticated: Bool = true
        private let results: [RemoteTrackDTO]

        init(platform: MusicPlatform, results: [RemoteTrackDTO]) {
            self.platform = platform
            self.results = results
        }

        func fetchPlaylists() async throws -> [RemotePlaylistDTO] { [] }
        func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO] { [] }
        func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO] { results }
        func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL? { nil }
        func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument? { nil }
    }

    @Test func matchesExactISRCAcrossDifferentTitles() async {
        let matcher = CrossPlatformMatcher()
        let provider = StubProvider(platform: .spotify, results: [
            RemoteTrackDTO(
                platform: .spotify,
                externalTrackID: "sp-exact-isrc",
                title: "Sunny Day (Special Edition)",
                artist: "Jay Chou",
                durationSeconds: 270,
                isrc: "TWK230301001"
            )
        ])
        let sourceTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "nc-1",
            title: "晴天",
            artist: "周杰倫",
            album: "葉惠美",
            durationSeconds: 269,
            isrc: "TWK230301001",
            primarySource: .netease,
            bindings: []
        )

        let matched = await matcher.match(track: sourceTrack, targetPlatform: .spotify, using: provider)
        #expect(matched?.externalTrackID == "sp-exact-isrc")
        #expect(matched?.confidence == 1.0)
    }

    @Test func rejectsLiveVersionWithDurationMismatchOver4Seconds() async {
        let matcher = CrossPlatformMatcher()
        let provider = StubProvider(platform: .appleMusic, results: [
            RemoteTrackDTO(
                platform: .appleMusic,
                externalTrackID: "am-live",
                title: "晴天 (Live 2024)",
                artist: "周杰倫",
                durationSeconds: 287
            )
        ])
        let sourceTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "nc-1",
            title: "晴天",
            artist: "周杰倫",
            album: "葉惠美",
            durationSeconds: 269,
            primarySource: .netease,
            bindings: []
        )

        let matched = await matcher.match(track: sourceTrack, targetPlatform: .appleMusic, using: provider)
        #expect(matched == nil)
    }

    @Test func matchesNormalizedSimplifiedTraditionalAndRemasteredWithin4Seconds() async {
        let matcher = CrossPlatformMatcher()
        let provider = StubProvider(platform: .appleMusic, results: [
            RemoteTrackDTO(
                platform: .appleMusic,
                externalTrackID: "am-remaster",
                title: "晴天 (Remastered)",
                artist: "周杰伦",
                durationSeconds: 271
            )
        ])
        let sourceTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "nc-1",
            title: "晴天",
            artist: "周杰倫",
            album: "葉惠美",
            durationSeconds: 269,
            primarySource: .netease,
            bindings: []
        )

        let matched = await matcher.match(track: sourceTrack, targetPlatform: .appleMusic, using: provider)
        #expect(matched?.externalTrackID == "am-remaster")
        #expect((matched?.confidence ?? 0) >= 0.85)
    }

    @Test func matchesYouTubeTopicAndLyricVideoWithinToleranceWhileRejectingLongMV() async {
        let matcher = CrossPlatformMatcher()
        let provider = StubProvider(platform: .youtubeMusic, results: [
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: "yt-mv-long",
                title: "SLANDER - Love Is Gone (ft. Dylan Matthew) [Official Music Video]",
                artist: "SLANDER",
                durationSeconds: 315
            ),
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: "yt-topic",
                title: "Love Is Gone",
                artist: "SLANDER - Topic",
                durationSeconds: 255
            ),
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: "yt-acoustic",
                title: "SLANDER - Love Is Gone ft. Dylan Matthew (Acoustic)",
                artist: "SLANDER",
                durationSeconds: 179
            )
        ])
        let spotifySource = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "sp-love-is-gone",
            title: "Love Is Gone",
            artist: "SLANDER, Dylan Matthew",
            album: "Love Is Gone",
            durationSeconds: 256,
            primarySource: .spotify,
            bindings: []
        )

        let matched = await matcher.match(track: spotifySource, targetPlatform: .youtubeMusic, using: provider)
        #expect(matched?.externalTrackID == "yt-topic")
        #expect((matched?.confidence ?? 0) >= 0.80)
    }

    @Test func matchesCJKTrackAgainstYouTubeArtTrackAndBilingualLyricVideoWhileRejectingInstrumental() async {
        let matcher = CrossPlatformMatcher()
        let spotifyCJKSource = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "sp-duyao",
            title: "毒藥",
            artist: "蕭秉治",
            album: "狂人",
            durationSeconds: 205,
            primarySource: .spotify,
            bindings: []
        )

        let artTrackProvider = StubProvider(platform: .youtubeMusic, results: [
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: "rgTQYCo0WCM",
                title: "蕭秉治Xiao Bing Chih [ 毒藥 Addiction ] Official Music Video",
                artist: "相信音樂BinMusic",
                durationSeconds: 301
            ),
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: "Zm0VQ4c_nhQ",
                title: "（伴奏版）毒药- 萧秉治 《歌词拼音》【你是我唯一的毒药】",
                artist: "music soul",
                durationSeconds: 205
            ),
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: "8Its_2KkbcM",
                title: "毒藥",
                artist: "蕭秉治",
                durationSeconds: 206
            ),
            RemoteTrackDTO(
                platform: .youtubeMusic,
                externalTrackID: "9266-3UZAJU",
                title: "蕭秉治Xiao Bing Chih - 毒藥 Addiction【你是我唯一的毒藥，就算幸福成癮我還是控制不了】[ 歌詞 ]",
                artist: "TWKchannel",
                durationSeconds: 212
            )
        ])

        let matches = await matcher.matchCandidates(track: spotifyCJKSource, targetPlatform: .youtubeMusic, using: artTrackProvider, maxResults: 5)
        let matchedIDs = matches.map(\.externalTrackID)
        #expect(matchedIDs.contains("8Its_2KkbcM"))
        #expect(matchedIDs.contains("9266-3UZAJU"))
        #expect(!matchedIDs.contains("rgTQYCo0WCM"))
        #expect(!matchedIDs.contains("Zm0VQ4c_nhQ"))
        #expect(matches.first?.externalTrackID == "8Its_2KkbcM")
    }
}
