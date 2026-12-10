import Testing
import Foundation
@preconcurrency import SwiftData
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

@MainActor
struct UnifiedPlaybackCoordinatorTests {
    private final class MockPlaybackEngine: PlaybackEngine, @unchecked Sendable {
        let platform: MusicPlatform
        let capabilities: EngineCapabilities
        let requiresDirectStreamURL: Bool
        let events: AsyncStream<EngineEvent>
        private let continuation: AsyncStream<EngineEvent>.Continuation

        var stoppedCount = 0
        var loadedBindings: [TrackSourceBinding] = []
        var batchedQueues: [[TrackSourceBinding]] = []
        var suspendBeforeLoadID: String?
        var failingTrackIDs: Set<String> = []
        private var pendingGate: CheckedContinuation<Void, Never>?

        init(
            platform: MusicPlatform,
            capabilities: EngineCapabilities = [.playPauseSeek, .backgroundAudio],
            requiresDirectStreamURL: Bool = false
        ) {
            self.platform = platform
            self.capabilities = capabilities
            self.requiresDirectStreamURL = requiresDirectStreamURL
            var captured: AsyncStream<EngineEvent>.Continuation!
            self.events = AsyncStream { captured = $0 }
            self.continuation = captured
        }

        func releasePendingLoad() {
            pendingGate?.resume()
            pendingGate = nil
        }

        func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
            if suspendBeforeLoadID == binding.externalTrackID {
                await withCheckedContinuation { cont in
                    self.pendingGate = cont
                }
            }
            try Task.checkCancellation()
            if failingTrackIDs.contains(binding.externalTrackID) {
                continuation.yield(.stateChanged(.failed("Simulated error"), isPlaying: false))
                throw PlaybackCoordinatorError.trackUnavailable(platform)
            }
            loadedBindings.append(binding)
            continuation.yield(.stateChanged(.ready, isPlaying: true))
        }

        func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
            batchedQueues.append(bindings)
        }

        func pause() async {
            continuation.yield(.stateChanged(.ready, isPlaying: false))
        }

        func resume() async {
            continuation.yield(.stateChanged(.ready, isPlaying: true))
        }

        func stop() async {
            stoppedCount += 1
        }

        func seek(to time: TimeInterval) async {
            continuation.yield(.progress(currentTime: time, duration: 180))
        }

        func setPlaybackRate(_ rate: Float) async {}
    }

    private actor StubProvider: MusicPlatformProvider {
        let platform: MusicPlatform
        let isAuthenticated: Bool = true
        let searchResults: [RemoteTrackDTO]
        let streamURLResolver: @Sendable (String) -> URL?

        init(
            platform: MusicPlatform,
            searchResults: [RemoteTrackDTO] = [],
            streamURLResolver: @escaping @Sendable (String) -> URL? = { URL(string: "https://example.com/\($0).mp3") }
        ) {
            self.platform = platform
            self.searchResults = searchResults
            self.streamURLResolver = streamURLResolver
        }

        func fetchPlaylists() async throws -> [RemotePlaylistDTO] { [] }
        func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO] { [] }
        func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO] { searchResults }
        func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL? {
            streamURLResolver(externalTrackID)
        }
        func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument? { nil }
    }

    private final class MockNowPlayingController: NowPlayingControlling, @unchecked Sendable {
        var activeCount = 0
        var relinquishedCount = 0
        var lastTitle: String?

        func updateNowPlaying(title: String, artist: String, album: String, duration: TimeInterval, elapsed: TimeInterval, rate: Float, isPlaying: Bool, artworkURL: URL?) {
            activeCount += 1
            lastTitle = title
        }

        func relinquishOwnership() {
            relinquishedCount += 1
        }
    }

    private func makeCoordinator(
        engines: [MusicPlatform: PlaybackEngine],
        providers: [MusicPlatform: MusicPlatformProvider] = [:],
        nowPlaying: NowPlayingControlling = MockNowPlayingController(),
        preferPrimary: Bool = false,
        preferredPlatform: MusicPlatform? = nil
    ) throws -> (UnifiedPlaybackCoordinator, ConfigStore) {
        let suiteName = "com.personal.primedonut.coord.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let config = ConfigStore(defaults: defaults)
        config.preferPrimaryEngine = preferPrimary
        config.preferredPrimaryPlatform = preferredPlatform

        let container = try PersistenceContainer.makeContainer(inMemoryOnly: true)
        let library = LibraryActor(modelContainer: container)
        let coordinator = UnifiedPlaybackCoordinator(
            engines: engines,
            providers: providers,
            matcher: CrossPlatformMatcher(),
            lyricsService: LyricsAggregatorService(),
            libraryActor: library,
            configStore: config,
            audioSession: AudioSessionController(),
            nowPlaying: nowPlaying,
            sleepTimer: SleepTimerService()
        )
        return (coordinator, config)
    }

    @Test func respectsOverrideBeforePreferPrimaryBeforePrimarySource() async throws {
        let localEngine = MockPlaybackEngine(platform: .local)
        let neteaseEngine = MockPlaybackEngine(platform: .netease)
        let appleEngine = MockPlaybackEngine(platform: .appleMusic)

        let appleProvider = StubProvider(platform: .appleMusic, searchResults: [
            RemoteTrackDTO(platform: .appleMusic, externalTrackID: "am-matched", title: "Demo", artist: "Singer", durationSeconds: 180, isrc: "ISRC1")
        ])

        let (coordinator, _) = try makeCoordinator(
            engines: [.local: localEngine, .netease: neteaseEngine, .appleMusic: appleEngine],
            providers: [.appleMusic: appleProvider],
            preferPrimary: true,
            preferredPlatform: .appleMusic
        )

        let overrideTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "loc-1",
            title: "Demo",
            artist: "Singer",
            album: "Album",
            durationSeconds: 180,
            isrc: "ISRC1",
            primarySource: .local,
            preferredOverrideSource: .netease,
            bindings: [
                TrackSourceBinding(platform: .local, externalTrackID: "loc-1", durationSeconds: 180),
                TrackSourceBinding(platform: .netease, externalTrackID: "nc-override", durationSeconds: 180)
            ]
        )
        await coordinator.play(track: overrideTrack, inQueue: [overrideTrack])
        #expect(coordinator.state.activeEnginePlatform == .netease)
        #expect(neteaseEngine.loadedBindings.first?.externalTrackID == "nc-override")

        let preferPrimaryTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "loc-2",
            title: "Demo",
            artist: "Singer",
            album: "Album",
            durationSeconds: 180,
            isrc: "ISRC1",
            primarySource: .local,
            preferredOverrideSource: nil,
            bindings: [TrackSourceBinding(platform: .local, externalTrackID: "loc-2", durationSeconds: 180)]
        )
        await coordinator.play(track: preferPrimaryTrack, inQueue: [preferPrimaryTrack])
        #expect(coordinator.state.activeEnginePlatform == .appleMusic)
        #expect(appleEngine.loadedBindings.first?.externalTrackID == "am-matched")
    }

    @Test func stopsPreviousEngineAndBatchesSamePlatformNextTracks() async throws {
        let localEngine = MockPlaybackEngine(platform: .local)
        let neteaseEngine = MockPlaybackEngine(platform: .netease)
        let (coordinator, _) = try makeCoordinator(engines: [.local: localEngine, .netease: neteaseEngine])

        let t1 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "loc-1", title: "L1", artist: "A", album: "", durationSeconds: 100, primarySource: .local, bindings: [TrackSourceBinding(platform: .local, externalTrackID: "loc-1", streamURLString: "file:///1.wav", durationSeconds: 100)])
        let t2 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "nc-1", title: "N1", artist: "B", album: "", durationSeconds: 100, primarySource: .netease, bindings: [TrackSourceBinding(platform: .netease, externalTrackID: "nc-1", streamURLString: "https://example.com/nc-1.mp3", durationSeconds: 100)])
        let t3 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "nc-2", title: "N2", artist: "C", album: "", durationSeconds: 100, primarySource: .netease, bindings: [TrackSourceBinding(platform: .netease, externalTrackID: "nc-2", streamURLString: "https://example.com/nc-2.mp3", durationSeconds: 100)])
        let t4 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "nc-3", title: "N3", artist: "D", album: "", durationSeconds: 100, primarySource: .netease, bindings: [TrackSourceBinding(platform: .netease, externalTrackID: "nc-3", streamURLString: nil, durationSeconds: 100)])

        await coordinator.play(track: t1, inQueue: [t1, t2, t3, t4])
        #expect(coordinator.state.activeEnginePlatform == .local)

        await coordinator.play(track: t2, inQueue: [t1, t2, t3, t4])
        #expect(localEngine.stoppedCount == 1)
        #expect(coordinator.state.activeEnginePlatform == .netease)
        #expect(neteaseEngine.batchedQueues.last?.map(\.externalTrackID) == ["nc-2"])
    }

    @Test func nowPlayingControllerYieldsOwnershipForOutOfProcessMusicKit() async throws {
        let localEngine = MockPlaybackEngine(platform: .local)
        let appleEngine = MockPlaybackEngine(platform: .appleMusic)
        let nowPlaying = MockNowPlayingController()
        let (coordinator, _) = try makeCoordinator(
            engines: [.local: localEngine, .appleMusic: appleEngine],
            nowPlaying: nowPlaying
        )

        let localTrack = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "l1", title: "Local", artist: "A", album: "", durationSeconds: 100, primarySource: .local, bindings: [TrackSourceBinding(platform: .local, externalTrackID: "l1", durationSeconds: 100)])
        await coordinator.play(track: localTrack, inQueue: [localTrack])
        #expect(nowPlaying.activeCount >= 1)

        let appleTrack = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "a1", title: "Apple", artist: "B", album: "", durationSeconds: 100, primarySource: .appleMusic, bindings: [TrackSourceBinding(platform: .appleMusic, externalTrackID: "a1", durationSeconds: 100)])
        await coordinator.play(track: appleTrack, inQueue: [appleTrack])
        #expect(nowPlaying.relinquishedCount >= 1)
    }

    @Test func rapidDoublePlayCancelsEarlierLoadTask() async throws {
        let localEngine = MockPlaybackEngine(platform: .local)
        localEngine.suspendBeforeLoadID = "track-A"
        let (coordinator, _) = try makeCoordinator(engines: [.local: localEngine])

        let trackA = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "track-A", title: "Track A", artist: "A", album: "", durationSeconds: 100, primarySource: .local, bindings: [TrackSourceBinding(platform: .local, externalTrackID: "track-A", durationSeconds: 100)])
        let trackB = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "track-B", title: "Track B", artist: "B", album: "", durationSeconds: 100, primarySource: .local, bindings: [TrackSourceBinding(platform: .local, externalTrackID: "track-B", durationSeconds: 100)])

        let firstPlay = Task {
            await coordinator.play(track: trackA, inQueue: [trackA, trackB])
        }
        try await Task.sleep(for: .milliseconds(30))

        await coordinator.play(track: trackB, inQueue: [trackA, trackB])
        localEngine.releasePendingLoad()
        await firstPlay.value

        #expect(coordinator.state.currentTrackID == trackB.id)
        #expect(coordinator.state.currentTitle == "Track B")
        #expect(!localEngine.loadedBindings.contains(where: { $0.externalTrackID == "track-A" }))
    }

    @Test func toggleCurrentFavoriteUpdatesCurrentTrackAndQueue() async throws {
        let localEngine = MockPlaybackEngine(platform: .local)
        let container = try PersistenceContainer.makeContainer(inMemoryOnly: true)
        let library = LibraryActor(modelContainer: container)
        let trackID = try await library.upsertTracks([
            RemoteTrackDTO(platform: .local, externalTrackID: "loc-fav", title: "Fav", artist: "Artist", durationSeconds: 90)
        ]).first!
        let snapshot = try #require(try await library.fetchTrackSnapshot(trackID: trackID))

        let suite = "com.personal.primedonut.fav.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let coordinator = UnifiedPlaybackCoordinator(
            engines: [.local: localEngine],
            providers: [:],
            matcher: CrossPlatformMatcher(),
            lyricsService: LyricsAggregatorService(),
            libraryActor: library,
            configStore: ConfigStore(defaults: defaults),
            audioSession: AudioSessionController(),
            nowPlaying: MockNowPlayingController(),
            sleepTimer: SleepTimerService()
        )

        await coordinator.play(track: snapshot, inQueue: [snapshot])
        await coordinator.toggleCurrentFavorite()

        #expect(coordinator.currentTrack?.isFavorite == true)
        #expect(coordinator.queue.first?.isFavorite == true)
        let persisted = try #require(try await library.fetchTrackSnapshot(trackID: trackID))
        #expect(persisted.isFavorite == true)
    }

    @Test func unsupportedEngineStopsActiveEngineAndClearsIsPlaying() async throws {
        let localEngine = MockPlaybackEngine(platform: .local)
        let (coordinator, _) = try makeCoordinator(engines: [.local: localEngine])

        let t1 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "loc-1", title: "Local", artist: "A", album: "", durationSeconds: 100, primarySource: .local, bindings: [TrackSourceBinding(platform: .local, externalTrackID: "loc-1", durationSeconds: 100)])
        let t2 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "sp-1", title: "Spotify", artist: "B", album: "", durationSeconds: 100, primarySource: .spotify, bindings: [TrackSourceBinding(platform: .spotify, externalTrackID: "sp-1", durationSeconds: 100)])

        await coordinator.play(track: t1, inQueue: [t1, t2])
        #expect(coordinator.state.isPlaying == true)

        await coordinator.play(track: t2, inQueue: [t1, t2])
        #expect(localEngine.stoppedCount == 1)
        #expect(coordinator.state.isPlaying == false)
    }

    @Test func repeatOneDoesNotBatchNextTracks() async throws {
        let neteaseEngine = MockPlaybackEngine(platform: .netease)
        let (coordinator, _) = try makeCoordinator(engines: [.netease: neteaseEngine])
        coordinator.setLoopMode(.repeatOne)

        let n1 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "nc-1", title: "N1", artist: "A", album: "", durationSeconds: 100, primarySource: .netease, bindings: [TrackSourceBinding(platform: .netease, externalTrackID: "nc-1", streamURLString: "https://example.com/1.mp3", durationSeconds: 100)])
        let n2 = UnifiedTrackSnapshot(id: UUID(), externalTrackID: "nc-2", title: "N2", artist: "B", album: "", durationSeconds: 100, primarySource: .netease, bindings: [TrackSourceBinding(platform: .netease, externalTrackID: "nc-2", streamURLString: "https://example.com/2.mp3", durationSeconds: 100)])

        await coordinator.play(track: n1, inQueue: [n1, n2])
        #expect(neteaseEngine.batchedQueues.isEmpty)
    }

    @Test func nowPlayingControllerDisablesCommandsOnRelinquish() {
        let controller = NowPlayingController()
        controller.updateNowPlaying(title: "T", artist: "A", album: "", duration: 60, elapsed: 0, rate: 1, isPlaying: true, artworkURL: nil)
        #expect(controller.isCommandCenterOwned == true)
        controller.relinquishOwnership()
        #expect(controller.isCommandCenterOwned == false)
    }

    @Test func fallsBackFromUnplayableSpotifyToYouTubeMusicFirst() async throws {
        let spotifyEngine = MockPlaybackEngine(platform: .spotify, requiresDirectStreamURL: true)
        let neteaseEngine = MockPlaybackEngine(platform: .netease, requiresDirectStreamURL: true)
        let appleEngine = MockPlaybackEngine(platform: .appleMusic, requiresDirectStreamURL: false)
        let youtubeEngine = MockPlaybackEngine(platform: .youtubeMusic, requiresDirectStreamURL: false)

        let spotifyProvider = StubProvider(platform: .spotify, streamURLResolver: { _ in nil })
        let neteaseProvider = StubProvider(
            platform: .netease,
            searchResults: [
                RemoteTrackDTO(platform: .netease, externalTrackID: "nc-vip", title: "Love Is Gone", artist: "SLANDER, Dylan Matthew", durationSeconds: 256)
            ],
            streamURLResolver: { _ in nil }
        )
        let appleProvider = StubProvider(
            platform: .appleMusic,
            searchResults: [
                RemoteTrackDTO(platform: .appleMusic, externalTrackID: "am-love", title: "Love Is Gone", artist: "SLANDER, Dylan Matthew", durationSeconds: 255)
            ],
            streamURLResolver: { _ in nil }
        )
        let youtubeProvider = StubProvider(
            platform: .youtubeMusic,
            searchResults: [
                RemoteTrackDTO(platform: .youtubeMusic, externalTrackID: "SQFLlWDWNLE", title: "Love Is Gone", artist: "SLANDER - Topic", durationSeconds: 255)
            ],
            streamURLResolver: { _ in nil }
        )

        let (coordinator, _) = try makeCoordinator(
            engines: [.spotify: spotifyEngine, .netease: neteaseEngine, .appleMusic: appleEngine, .youtubeMusic: youtubeEngine],
            providers: [.spotify: spotifyProvider, .netease: neteaseProvider, .appleMusic: appleProvider, .youtubeMusic: youtubeProvider]
        )

        let spotifyTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "sp-love",
            title: "Love Is Gone",
            artist: "SLANDER, Dylan Matthew",
            album: "Love Is Gone",
            durationSeconds: 256,
            primarySource: .spotify,
            bindings: [TrackSourceBinding(platform: .spotify, externalTrackID: "sp-love", streamURLString: nil, durationSeconds: 256)]
        )

        await coordinator.play(track: spotifyTrack, inQueue: [spotifyTrack])
        #expect(coordinator.state.isPlaying == true)
        // Priority order (2026-12-10): YouTube Music is the first
        // cross-platform fallback, ahead of Apple Music and NetEase.
        #expect(coordinator.state.activeEnginePlatform == .youtubeMusic)
        #expect(youtubeEngine.loadedBindings.first?.externalTrackID == "SQFLlWDWNLE")
        #expect(appleEngine.loadedBindings.isEmpty)
    }

    @Test func retriesSecondAppleCandidateWhenFirstCandidateThrowsTrackUnavailable() async throws {
        let spotifyEngine = MockPlaybackEngine(platform: .spotify, requiresDirectStreamURL: false)
        spotifyEngine.failingTrackIDs = ["sp-love-2"]
        let appleEngine = MockPlaybackEngine(platform: .appleMusic, requiresDirectStreamURL: false)
        appleEngine.failingTrackIDs = ["am-blocked"]
        let youtubeEngine = MockPlaybackEngine(platform: .youtubeMusic, requiresDirectStreamURL: false)
        // YouTube Music is now the first fallback (2026-12-10 priority);
        // make its match fail so the Apple candidate retry is exercised.
        youtubeEngine.failingTrackIDs = ["yt-match"]

        let spotifyProvider = StubProvider(platform: .spotify, streamURLResolver: { _ in nil })
        let appleProvider = StubProvider(
            platform: .appleMusic,
            searchResults: [
                RemoteTrackDTO(platform: .appleMusic, externalTrackID: "am-blocked", title: "Love Is Gone", artist: "SLANDER, Dylan Matthew", durationSeconds: 256),
                RemoteTrackDTO(platform: .appleMusic, externalTrackID: "am-playable", title: "Love Is Gone", artist: "SLANDER, Dylan Matthew", durationSeconds: 255)
            ],
            streamURLResolver: { _ in nil }
        )
        let youtubeProvider = StubProvider(
            platform: .youtubeMusic,
            searchResults: [
                RemoteTrackDTO(platform: .youtubeMusic, externalTrackID: "yt-match", title: "Love Is Gone", artist: "SLANDER", durationSeconds: 255)
            ],
            streamURLResolver: { _ in nil }
        )

        let (coordinator, _) = try makeCoordinator(
            engines: [.spotify: spotifyEngine, .appleMusic: appleEngine, .youtubeMusic: youtubeEngine],
            providers: [.spotify: spotifyProvider, .appleMusic: appleProvider, .youtubeMusic: youtubeProvider]
        )

        let spotifyTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "sp-love-2",
            title: "Love Is Gone",
            artist: "SLANDER, Dylan Matthew",
            album: "Love Is Gone",
            durationSeconds: 256,
            primarySource: .spotify,
            bindings: [TrackSourceBinding(platform: .spotify, externalTrackID: "sp-love-2", streamURLString: nil, durationSeconds: 256)]
        )

        await coordinator.play(track: spotifyTrack, inQueue: [spotifyTrack])
        #expect(coordinator.state.isPlaying == true)
        #expect(coordinator.state.activeEnginePlatform == .appleMusic)
        #expect(appleEngine.loadedBindings.map(\.externalTrackID) == ["am-playable"])
        #expect(youtubeEngine.loadedBindings.isEmpty)
    }

    @Test func avPlayerEngineFailsFastInsteadOfStallingAtZeroOnInvalidStream() async throws {
        let engine = AVPlayerEngine(platform: .spotify)
        let badBinding = TrackSourceBinding(
            platform: .spotify,
            externalTrackID: "bad-local-file",
            streamURLString: "file:///nonexistent_invalid_audio_12345.mp3",
            durationSeconds: 180
        )
        do {
            try await engine.loadAndPlay(binding: badBinding, startAt: 0)
            Issue.record("Expected AVPlayerEngine.loadAndPlay to throw trackUnavailable on an invalid stream.")
        } catch let error as PlaybackCoordinatorError {
            #expect(error == .trackUnavailable(.spotify))
        }
    }

    @Test func spotifyTracksTrySpotifyThenYouTubeMusicThenAppleMusic() async throws {
        let spotifyEngine = MockPlaybackEngine(platform: .spotify, requiresDirectStreamURL: false)
        let appleEngine = MockPlaybackEngine(platform: .appleMusic, requiresDirectStreamURL: false)
        let youtubeEngine = MockPlaybackEngine(platform: .youtubeMusic, requiresDirectStreamURL: false)

        let spotifyProvider = StubProvider(platform: .spotify, searchResults: [])
        let appleProvider = StubProvider(
            platform: .appleMusic,
            searchResults: [
                RemoteTrackDTO(platform: .appleMusic, externalTrackID: "am-match-2", title: "Second Song", artist: "Artist B", durationSeconds: 210)
            ],
            streamURLResolver: { _ in nil }
        )
        let youtubeProvider = StubProvider(
            platform: .youtubeMusic,
            searchResults: [
                RemoteTrackDTO(platform: .youtubeMusic, externalTrackID: "yt-match", title: "Sunny Song", artist: "Artist A", durationSeconds: 200),
                RemoteTrackDTO(platform: .youtubeMusic, externalTrackID: "yt-match-2", title: "Second Song", artist: "Artist B", durationSeconds: 210)
            ],
            streamURLResolver: { _ in nil }
        )

        let (coordinator, _) = try makeCoordinator(
            engines: [.spotify: spotifyEngine, .appleMusic: appleEngine, .youtubeMusic: youtubeEngine],
            providers: [.spotify: spotifyProvider, .appleMusic: appleProvider, .youtubeMusic: youtubeProvider]
        )

        // A Spotify track first tries its own source (the Spotify engine,
        // App Remote), even when matches exist on other platforms.
        let spotifyTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "sp-1",
            title: "Sunny Song",
            artist: "Artist A",
            album: "",
            durationSeconds: 200,
            primarySource: .spotify,
            bindings: [TrackSourceBinding(platform: .spotify, externalTrackID: "sp-1", durationSeconds: 200)]
        )
        await coordinator.play(track: spotifyTrack, inQueue: [spotifyTrack])
        #expect(coordinator.state.isPlaying == true)
        #expect(coordinator.state.activeEnginePlatform == .spotify)
        #expect(spotifyEngine.loadedBindings.first?.externalTrackID == "sp-1")
        #expect(youtubeEngine.loadedBindings.isEmpty)

        // When the Spotify engine cannot play a track, the first fallback
        // is YouTube Music (priority order 2026-12-10: YouTube Music ->
        // Spotify -> Apple Music -> NetEase).
        spotifyEngine.failingTrackIDs = ["sp-2"]
        let fallbackTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "sp-2",
            title: "Second Song",
            artist: "Artist B",
            album: "",
            durationSeconds: 210,
            primarySource: .spotify,
            bindings: [TrackSourceBinding(platform: .spotify, externalTrackID: "sp-2", durationSeconds: 210)]
        )
        await coordinator.play(track: fallbackTrack, inQueue: [fallbackTrack])
        #expect(coordinator.state.isPlaying == true)
        #expect(coordinator.state.activeEnginePlatform == .youtubeMusic)
        #expect(youtubeEngine.loadedBindings.first?.externalTrackID == "yt-match-2")
        #expect(appleEngine.loadedBindings.isEmpty)

        // If YouTube Music also fails, Apple Music is next in the order.
        spotifyEngine.failingTrackIDs = ["sp-2", "sp-3"]
        youtubeEngine.failingTrackIDs = ["yt-match-2"]
        let thirdTrack = UnifiedTrackSnapshot(
            id: UUID(),
            externalTrackID: "sp-3",
            title: "Second Song",
            artist: "Artist B",
            album: "",
            durationSeconds: 210,
            primarySource: .spotify,
            bindings: [TrackSourceBinding(platform: .spotify, externalTrackID: "sp-3", durationSeconds: 210)]
        )
        await coordinator.play(track: thirdTrack, inQueue: [thirdTrack])
        #expect(coordinator.state.isPlaying == true)
        #expect(coordinator.state.activeEnginePlatform == .appleMusic)
        #expect(appleEngine.loadedBindings.first?.externalTrackID == "am-match-2")
    }
}
