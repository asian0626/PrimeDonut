import Foundation
import Observation

public enum PlaybackCoordinatorError: Error, LocalizedError, Equatable, Sendable {
    case engineUnavailable(MusicPlatform)
    case missingStreamURL
    case trackUnavailable(MusicPlatform)

    public var errorDescription: String? {
        switch self {
        case .engineUnavailable(let platform):
            return "Playback engine for \(platform.rawValue) is not available yet."
        case .missingStreamURL:
            return "No playable audio stream URL was found for this track."
        case .trackUnavailable(let platform):
            return "Track could not be loaded on \(platform.rawValue)."
        }
    }
}

@Observable
@MainActor
public final class UnifiedPlaybackCoordinator {
    public private(set) var state: PlaybackState
    public private(set) var queue: [UnifiedTrackSnapshot] = []
    public private(set) var currentIndex: Int?
    public private(set) var currentLyrics: LyricsDocument?
    public private(set) var currentTrack: UnifiedTrackSnapshot?

    private let engines: [MusicPlatform: PlaybackEngine]
    private let providers: [MusicPlatform: MusicPlatformProvider]
    private let matcher: CrossPlatformMatcher
    private let lyricsService: LyricsAggregatorService
    private let libraryActor: LibraryActor
    private let configStore: ConfigStore
    private let audioSession: AudioSessionController
    private let nowPlaying: NowPlayingControlling
    public let sleepTimer: SleepTimerService

    private var activeEngine: PlaybackEngine?
    private var loadTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var autoAdvanceTask: Task<Void, Never>?

    public var noStreamFailureMessageProvider: (@MainActor () -> String)?
    public var lastResortStreamResolver: (@Sendable (UnifiedTrackSnapshot) async -> URL?)?

    public init(
        engines: [MusicPlatform: PlaybackEngine],
        providers: [MusicPlatform: MusicPlatformProvider],
        matcher: CrossPlatformMatcher,
        lyricsService: LyricsAggregatorService,
        libraryActor: LibraryActor,
        configStore: ConfigStore,
        audioSession: AudioSessionController,
        nowPlaying: NowPlayingControlling,
        sleepTimer: SleepTimerService
    ) {
        self.engines = engines
        self.providers = providers
        self.matcher = matcher
        self.lyricsService = lyricsService
        self.libraryActor = libraryActor
        self.configStore = configStore
        self.audioSession = audioSession
        self.nowPlaying = nowPlaying
        self.sleepTimer = sleepTimer
        self.state = PlaybackState()
    }

    public func play(track: UnifiedTrackSnapshot, inQueue newQueue: [UnifiedTrackSnapshot]) async {
        self.queue = newQueue
        self.currentIndex = newQueue.firstIndex(where: { $0.id == track.id }) ?? 0
        await startPlayback(of: track, resumeAt: 0)
    }

    public func switchSource(for track: UnifiedTrackSnapshot, to binding: TrackSourceBinding) async {
        let resumeTime = (currentTrack?.id == track.id) ? state.currentTime : 0
        try? await libraryActor.attachBinding(binding, toTrack: track.id, setOverride: true)
        var updated = track
        updated.preferredOverrideSource = binding.platform
        if let idx = updated.bindings.firstIndex(where: { $0.platform == binding.platform }) {
            updated.bindings[idx] = binding
        } else {
            updated.bindings.append(binding)
        }
        if let qIdx = queue.firstIndex(where: { $0.id == updated.id }) {
            queue[qIdx] = updated
        }
        await startPlayback(of: updated, resumeAt: resumeTime)
    }

    public func togglePlayPause() async {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = nil
        guard let engine = activeEngine else { return }
        if state.isPlaying {
            await engine.pause()
            state.isPlaying = false
        } else {
            if state.activeEnginePlatform != .spotify && state.activeEnginePlatform != .appleMusic {
                audioSession.activateSession()
            }
            await engine.resume()
            state.isPlaying = true
        }
        syncNowPlayingIfOwned()
    }

    public func nextTrack() async {
        guard !queue.isEmpty else { return }
        let nextIdx: Int
        switch state.loopMode {
        case .repeatOne:
            nextIdx = currentIndex ?? 0
        case .shuffle:
            if queue.count > 1, let current = currentIndex {
                var candidate = Int.random(in: 0..<queue.count)
                if candidate == current {
                    candidate = (current + 1) % queue.count
                }
                nextIdx = candidate
            } else {
                nextIdx = 0
            }
        case .sequential:
            nextIdx = ((currentIndex ?? -1) + 1) % queue.count
        }
        currentIndex = nextIdx
        await startPlayback(of: queue[nextIdx], resumeAt: 0)
    }

    public func previousTrack() async {
        guard !queue.isEmpty else { return }
        if state.currentTime > 3.0 {
            await seek(to: 0)
            return
        }
        let prevIdx = ((currentIndex ?? 0) - 1 + queue.count) % queue.count
        currentIndex = prevIdx
        await startPlayback(of: queue[prevIdx], resumeAt: 0)
    }

    public func seek(to seconds: TimeInterval) async {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = nil
        let clamped = min(max(seconds, 0), max(state.duration, seconds))
        state.currentTime = clamped
        await activeEngine?.seek(to: clamped)
        syncNowPlayingIfOwned()
    }

    public func skip(by delta: TimeInterval) async {
        await seek(to: state.currentTime + delta)
    }

    public func setRate(_ rate: Float) async {
        let clamped = min(max(rate, 0.5), 2.0)
        state.playbackRate = clamped
        await activeEngine?.setPlaybackRate(clamped)
        syncNowPlayingIfOwned()
    }

    public func setLoopMode(_ mode: LoopMode) {
        state.loopMode = mode
    }

    public func cycleLoopMode() {
        let all = LoopMode.allCases
        let idx = all.firstIndex(of: state.loopMode) ?? 0
        state.loopMode = all[(idx + 1) % all.count]
    }

    public func insertNext(_ track: UnifiedTrackSnapshot) {
        if queue.isEmpty {
            queue = [track]
            currentIndex = 0
            return
        }
        let targetIndex = min((currentIndex ?? 0) + 1, queue.count)
        queue.insert(track, at: targetIndex)
    }

    public func removeFromQueue(at index: Int) {
        guard queue.indices.contains(index) else { return }
        queue.remove(at: index)
        if let current = currentIndex {
            if index < current {
                currentIndex = current - 1
            } else if index == current {
                currentIndex = queue.isEmpty ? nil : min(current, queue.count - 1)
            }
        }
    }

    public func clearQueue() {
        queue.removeAll()
        currentIndex = nil
    }

    public func toggleCurrentFavorite() async {
        guard let track = currentTrack else { return }
        if let updated = try? await libraryActor.toggleFavorite(trackID: track.id) {
            var copy = track
            copy.isFavorite = updated
            currentTrack = copy
            for idx in queue.indices where queue[idx].id == track.id {
                queue[idx].isFavorite = updated
            }
        }
    }

    public func toggleFavorite(trackID: UUID) async {
        if let updated = try? await libraryActor.toggleFavorite(trackID: trackID) {
            if var current = currentTrack, current.id == trackID {
                current.isFavorite = updated
                currentTrack = current
            }
            for idx in queue.indices where queue[idx].id == trackID {
                queue[idx].isFavorite = updated
            }
        }
    }

    private func startPlayback(of track: UnifiedTrackSnapshot, resumeAt: TimeInterval) async {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = nil
        loadTask?.cancel()
        lyricsTask?.cancel()

        let task = Task { @MainActor [weak self] in
            guard let self else { return }

            let resolvedBinding = await self.resolveTargetBinding(for: track)
            guard !Task.isCancelled else { return }

            guard let targetEngine = self.engines[resolvedBinding.platform] else {
                if let previous = self.activeEngine {
                    await previous.stop()
                    self.activeEngine = nil
                }
                self.nowPlaying.relinquishOwnership()
                self.currentTrack = track
                self.state.currentTrackID = track.id
                self.state.currentTitle = track.title
                self.state.currentArtist = track.artist
                self.state.currentAlbum = track.album
                self.state.artworkURLString = track.artworkURLString
                self.state.activeEnginePlatform = nil
                self.state.isPlaying = false
                self.state.bufferingState = .failed("error.engine.unavailable")
                self.state.errorMessage = PlaybackCoordinatorError.engineUnavailable(resolvedBinding.platform).localizedDescription
                return
            }

            var playableBinding = resolvedBinding
            if targetEngine.requiresDirectStreamURL,
               playableBinding.streamURLString == nil,
               let provider = self.providers[playableBinding.platform] {
                if let url = try? await provider.resolvePlayableStreamURL(
                    externalTrackID: playableBinding.externalTrackID,
                    quality: self.configStore.audioQuality
                ) {
                    playableBinding.streamURLString = url.absoluteString
                }
            }
            guard !Task.isCancelled else { return }

            var attempts: [(engine: PlaybackEngine, binding: TrackSourceBinding, persistBinding: Bool)] = []
            var seenAttemptKeys: Set<String> = []
            func appendAttempt(_ engine: PlaybackEngine, _ binding: TrackSourceBinding, _ persist: Bool) {
                let key = "\(engine.platform.rawValue):\(binding.externalTrackID)"
                guard seenAttemptKeys.insert(key).inserted else { return }
                attempts.append((engine, binding, persist))
            }

            // Playback priority (user decision 2026-12-10): YouTube Music
            // first (the site player — music.youtube.com in a full-size
            // WKWebView, see YouTubeSitePlayerEngine), then Spotify (App
            // Remote plays full tracks through the Spotify app), Apple
            // Music third, NetEase last. The target attempt below is the
            // resolved binding (the "prefer primary engine" setting
            // defaults to YouTube Music); the cross-platform fallbacks
            // further down follow the same order.
            if !targetEngine.requiresDirectStreamURL || playableBinding.streamURLString != nil {
                appendAttempt(targetEngine, playableBinding, false)
            }

            // If preferPrimaryEngine overrode primarySource, keep original primarySource as immediate backup.
            if resolvedBinding.platform != track.primarySource,
               let primaryEngine = self.engines[track.primarySource] {
                var nativeBinding = track.binding(for: track.primarySource) ?? TrackSourceBinding(
                    platform: track.primarySource,
                    externalTrackID: track.externalTrackID,
                    isrc: track.isrc,
                    durationSeconds: track.durationSeconds
                )
                if primaryEngine.requiresDirectStreamURL,
                   nativeBinding.streamURLString == nil,
                   let primaryProvider = self.providers[track.primarySource],
                   let resolvedURL = try? await primaryProvider.resolvePlayableStreamURL(
                       externalTrackID: nativeBinding.externalTrackID,
                       quality: self.configStore.audioQuality
                   ) {
                    nativeBinding.streamURLString = resolvedURL.absoluteString
                }
                if !primaryEngine.requiresDirectStreamURL || nativeBinding.streamURLString != nil {
                    appendAttempt(primaryEngine, nativeBinding, false)
                }
            }
            guard !Task.isCancelled else { return }

            guard !Task.isCancelled else { return }

            // Backup candidates on the same platform (e.g. non-blocked YouTube upload or unlocked NetEase release)
            if resolvedBinding.platform == .netease,
                      playableBinding.streamURLString == nil,
                      let ncProvider = self.providers[.netease] {
                let ncCandidates = await self.matcher.matchCandidates(
                    track: track,
                    targetPlatform: .netease,
                    using: ncProvider,
                    maxResults: 3
                )
                for cand in ncCandidates where cand.externalTrackID != playableBinding.externalTrackID {
                    if let url = try? await ncProvider.resolvePlayableStreamURL(
                        externalTrackID: cand.externalTrackID,
                        quality: self.configStore.audioQuality
                    ) {
                        var upgraded = cand
                        upgraded.streamURLString = url.absoluteString
                        appendAttempt(targetEngine, upgraded, true)
                        break
                    }
                }
            }
            guard !Task.isCancelled else { return }

            // Cross-platform fallbacks in priority order (user decision
            // 2026-12-10): YouTube Music -> Spotify -> Apple Music ->
            // NetEase. YouTube Music and Spotify attempts are skipped
            // when the platform is not signed in (the YouTube site
            // player needs its login cookies; Spotify needs its OAuth
            // session for App Remote).
            for altPlatform in [MusicPlatform.youtubeMusic, .spotify, .appleMusic, .netease] where altPlatform != resolvedBinding.platform {
                guard let altProvider = self.providers[altPlatform],
                      let altEngine = self.engines[altPlatform] else {
                    continue
                }
                if altPlatform == .spotify || altPlatform == .youtubeMusic {
                    let isAuthed = await altProvider.isAuthenticated
                    guard isAuthed else { continue }
                }
                let candidates = await self.matcher.matchCandidates(
                    track: track,
                    targetPlatform: altPlatform,
                    using: altProvider,
                    maxResults: 3
                )
                guard !Task.isCancelled else { return }

                if altEngine.requiresDirectStreamURL {
                    var added = 0
                    for cand in candidates {
                        if let altURL = try? await altProvider.resolvePlayableStreamURL(
                            externalTrackID: cand.externalTrackID,
                            quality: self.configStore.audioQuality
                        ) {
                            var upgraded = cand
                            upgraded.streamURLString = altURL.absoluteString
                            appendAttempt(altEngine, upgraded, true)
                            added += 1
                            if added >= 2 { break }
                        }
                    }
                } else {
                    for cand in candidates.prefix(3) {
                        appendAttempt(altEngine, cand, true)
                    }
                }
            }
            guard !Task.isCancelled else { return }

            self.currentTrack = track
            self.state.currentTrackID = track.id
            self.state.currentTitle = track.title
            self.state.currentArtist = track.artist
            self.state.currentAlbum = track.album
            self.state.artworkURLString = track.artworkURLString
            self.state.activeEnginePlatform = targetEngine.platform
            self.state.activeCapabilities = targetEngine.capabilities
            self.state.duration = playableBinding.durationSeconds > 0 ? playableBinding.durationSeconds : track.durationSeconds
            self.state.currentTime = resumeAt
            self.state.bufferingState = .loading
            self.state.errorMessage = nil

            var lastError: Error?
            for attempt in attempts {
                guard !Task.isCancelled else { return }
                if let previous = self.activeEngine, previous !== attempt.engine {
                    await previous.stop()
                    guard !Task.isCancelled else { return }
                }
                self.activeEngine = attempt.engine
                self.subscribeToEngineEvents(attempt.engine)
                if attempt.engine.platform == .spotify || attempt.engine.platform == .appleMusic {
                    self.audioSession.deactivateForExternalPlayer()
                } else {
                    self.audioSession.configurePlaybackSession { [weak self] in
                        await self?.activeEngine?.pause()
                        self?.state.isPlaying = false
                    }
                }
                self.state.activeEnginePlatform = attempt.engine.platform
                self.state.activeCapabilities = attempt.engine.capabilities
                self.state.duration = attempt.binding.durationSeconds > 0 ? attempt.binding.durationSeconds : track.durationSeconds
                self.state.currentTime = resumeAt
                self.state.bufferingState = .loading
                self.state.errorMessage = nil

                do {
                    try await attempt.engine.loadAndPlay(binding: attempt.binding, startAt: resumeAt)
                    guard !Task.isCancelled else { return }
                    if attempt.persistBinding {
                        try? await self.libraryActor.attachBinding(attempt.binding, toTrack: track.id, setOverride: false)
                    }
                    await self.finalizeSuccessfulLoad(
                        track: track,
                        engine: attempt.engine,
                        binding: attempt.binding
                    )
                    return
                } catch is CancellationError {
                    return
                } catch {
                    lastError = error
                }
            }

            // Last-resort direct stream preview fallback (e.g. iTunes 256kbps preview for AVPlayerEngine)
            if let resolver = self.lastResortStreamResolver,
               let avEngine = self.engines[.local] ?? self.engines[.netease] ?? self.engines[.spotify],
               let previewURL = await resolver(track) {
                guard !Task.isCancelled else { return }
                if let previous = self.activeEngine, previous !== avEngine {
                    await previous.stop()
                    guard !Task.isCancelled else { return }
                }
                self.activeEngine = avEngine
                self.subscribeToEngineEvents(avEngine)
                self.audioSession.configurePlaybackSession { [weak self] in
                    await self?.activeEngine?.pause()
                    self?.state.isPlaying = false
                }
                self.state.activeEnginePlatform = avEngine.platform
                self.state.activeCapabilities = avEngine.capabilities
                let previewBinding = TrackSourceBinding(
                    platform: avEngine.platform,
                    externalTrackID: track.externalTrackID,
                    streamURLString: previewURL.absoluteString,
                    isrc: track.isrc,
                    durationSeconds: 30,
                    confidence: 0.75
                )
                self.state.duration = 30
                self.state.currentTime = 0
                self.state.bufferingState = .loading
                self.state.errorMessage = nil
                do {
                    try await avEngine.loadAndPlay(binding: previewBinding, startAt: 0)
                    guard !Task.isCancelled else { return }
                    await self.finalizeSuccessfulLoad(
                        track: track,
                        engine: avEngine,
                        binding: previewBinding
                    )
                    return
                } catch is CancellationError {
                    return
                } catch {
                    lastError = error
                }
            }

            guard !Task.isCancelled else { return }
            self.state.isPlaying = false
            let finalError = lastError ?? PlaybackCoordinatorError.missingStreamURL
            if let coordErr = finalError as? PlaybackCoordinatorError, coordErr == .missingStreamURL {
                let message = self.noStreamFailureMessageProvider?() ?? finalError.localizedDescription
                self.state.bufferingState = .failed(message)
                self.state.errorMessage = message
                if self.queue.count > 1 {
                    self.autoAdvanceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(10))
                        guard !Task.isCancelled else { return }
                        await self?.nextTrack()
                    }
                }
            } else {
                self.state.bufferingState = .failed(finalError.localizedDescription)
                self.state.errorMessage = finalError.localizedDescription
            }
        }
        loadTask = task
        await task.value
    }

    private func finalizeSuccessfulLoad(
        track: UnifiedTrackSnapshot,
        engine: PlaybackEngine,
        binding: TrackSourceBinding
    ) async {
        self.state.isPlaying = true
        self.state.bufferingState = .ready

        let batched = self.collectConsecutiveSamePlatformBindings(after: self.currentIndex, platform: engine.platform)
        if !batched.isEmpty {
            await engine.enqueueSameEngineBatch(batched)
        }

        self.syncNowPlayingIfOwned()
        try? await self.libraryActor.recordPlayback(trackID: track.id, playedSource: engine.platform)
        guard !Task.isCancelled else { return }

        self.loadLyricsAsync(for: track, resolvedPlatform: engine.platform, externalID: binding.externalTrackID)
    }

    private func resolveTargetBinding(for track: UnifiedTrackSnapshot) async -> TrackSourceBinding {
        // 1. Per-track manual override
        if let overridePlatform = track.preferredOverrideSource,
           engines[overridePlatform] != nil,
           let existing = track.binding(for: overridePlatform) {
            return existing
        }

        // 2. Global "Prefer Primary Engine" toggle
        // (Default is YouTube Music — user decision 2026-12-10: playback
        //  priority is YouTube Music -> Spotify -> Apple Music ->
        //  NetEase for every track, whatever its original source.)
        if configStore.preferPrimaryEngine,
           let preferred = configStore.preferredPrimaryPlatform,
           preferred != track.primarySource,
           engines[preferred] != nil {
            if let cached = track.binding(for: preferred) {
                return cached
            }
            if let provider = providers[preferred],
               let matched = await matcher.match(track: track, targetPlatform: preferred, using: provider) {
                try? await libraryActor.attachBinding(matched, toTrack: track.id, setOverride: false)
                return matched
            }
        }

        // 3. Fallback to track's primary source binding
        if let primary = track.binding(for: track.primarySource) {
            return primary
        }
        return TrackSourceBinding(
            platform: track.primarySource,
            externalTrackID: track.externalTrackID,
            durationSeconds: track.durationSeconds
        )
    }

    private func collectConsecutiveSamePlatformBindings(after index: Int?, platform: MusicPlatform) -> [TrackSourceBinding] {
        guard state.loopMode == .sequential,
              let index, index + 1 < queue.count else {
            return []
        }
        var upcoming: [TrackSourceBinding] = []
        for idx in (index + 1)..<queue.count {
            let item = queue[idx]
            let resolvedPlatform: MusicPlatform
            if let override = item.preferredOverrideSource {
                resolvedPlatform = override
            } else if configStore.preferPrimaryEngine, let preferred = configStore.preferredPrimaryPlatform {
                resolvedPlatform = preferred
            } else {
                resolvedPlatform = item.primarySource
            }
            guard resolvedPlatform == platform,
                  let binding = item.binding(for: platform),
                  platform == .appleMusic || platform == .youtubeMusic || binding.streamURLString != nil else {
                break
            }
            upcoming.append(binding)
        }
        return upcoming
    }

    private func subscribeToEngineEvents(_ engine: PlaybackEngine) {
        eventTask?.cancel()
        eventTask = Task { @MainActor [weak self] in
            for await event in engine.events {
                guard let self, !Task.isCancelled, self.activeEngine === engine else { return }
                switch event {
                case .stateChanged(let buffering, let isPlaying):
                    self.state.bufferingState = buffering
                    self.state.isPlaying = isPlaying
                    if case .failed(let message) = buffering {
                        self.state.errorMessage = message
                    }
                case .progress(let current, let duration):
                    self.state.currentTime = current
                    if duration > 0 {
                        self.state.duration = duration
                    }
                    case .didAdvanceToQueuedItem(let externalTrackID):
                        await self.handleQueuedAdvance(externalTrackID: externalTrackID)
                    case .didFinishTrack:
                        await self.nextTrack()
                    }
                }
            }
        }

    private func handleQueuedAdvance(externalTrackID: String?) async {
        guard let currentIndex, currentIndex + 1 < queue.count else {
            await nextTrack()
            return
        }
        let nextIdx = currentIndex + 1
        let next = queue[nextIdx]
        if let externalTrackID {
            let matchesNext = next.externalTrackID == externalTrackID
                || next.bindings.contains(where: { $0.externalTrackID == externalTrackID })
            guard matchesNext else {
                await nextTrack()
                return
            }
        }
        self.currentIndex = nextIdx
        self.currentTrack = next
        self.state.currentTrackID = next.id
        self.state.currentTitle = next.title
        self.state.currentArtist = next.artist
        self.state.currentAlbum = next.album
        self.state.artworkURLString = next.artworkURLString
        self.state.duration = next.durationSeconds
        self.state.currentTime = 0
        self.state.isPlaying = true
        self.syncNowPlayingIfOwned()
        if let platform = state.activeEnginePlatform {
            try? await libraryActor.recordPlayback(trackID: next.id, playedSource: platform)
            let resolvedID = next.binding(for: platform)?.externalTrackID ?? next.externalTrackID
            loadLyricsAsync(for: next, resolvedPlatform: platform, externalID: resolvedID)
        }
    }

    private func loadLyricsAsync(for track: UnifiedTrackSnapshot, resolvedPlatform: MusicPlatform, externalID: String) {
        lyricsTask?.cancel()
        currentLyrics = nil
        let provider = providers[resolvedPlatform] ?? providers[track.primarySource]
        lyricsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let doc = await self.lyricsService.loadLyrics(for: track) { _ in
                try? await provider?.fetchLyrics(externalTrackID: externalID)
            }
            guard !Task.isCancelled, self.currentTrack?.id == track.id else { return }
            self.currentLyrics = doc
        }
    }

    private func syncNowPlayingIfOwned() {
        guard let platform = state.activeEnginePlatform else { return }
        switch platform {
        case .appleMusic, .spotify:
            nowPlaying.relinquishOwnership()
        case .local, .netease, .youtubeMusic:
            nowPlaying.updateNowPlaying(
                title: state.currentTitle,
                artist: state.currentArtist,
                album: state.currentAlbum,
                duration: state.duration,
                elapsed: state.currentTime,
                rate: state.playbackRate,
                isPlaying: state.isPlaying,
                artworkURL: state.artworkURLString.flatMap(URL.init(string:))
            )
        }
    }
}
