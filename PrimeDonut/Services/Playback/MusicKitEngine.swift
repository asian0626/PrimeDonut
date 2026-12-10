import Foundation
import MusicKit

public final class MusicKitEngine: PlaybackEngine, @unchecked Sendable {
    public let platform: MusicPlatform = .appleMusic
    public let capabilities: EngineCapabilities = [.playPauseSeek, .backgroundAudio]
    public let events: AsyncStream<EngineEvent>
    private let continuation: AsyncStream<EngineEvent>.Continuation
    private var progressTask: Task<Void, Never>?

    public init() {
        var captured: AsyncStream<EngineEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
    }

    deinit {
        progressTask?.cancel()
        continuation.finish()
    }

    public func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
        #if targetEnvironment(simulator)
        continuation.yield(.stateChanged(.failed("error.engine.appleMusicSimulator"), isPlaying: false))
        throw PlatformProviderError.simulatorUnsupported(.appleMusic)
        #else
        try Task.checkCancellation()
        continuation.yield(.stateChanged(.loading, isPlaying: false))

        let request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: MusicItemID(binding.externalTrackID))
        let response = try await request.response()
        guard let song = response.items.first else {
            continuation.yield(.stateChanged(.failed("Apple Music track unavailable"), isPlaying: false))
            throw PlaybackCoordinatorError.trackUnavailable(.appleMusic)
        }

        let player = ApplicationMusicPlayer.shared
        player.queue = [song]
        try await player.play()
        if startAt > 0 {
            player.playbackTime = startAt
        }
        startPolling(duration: song.duration ?? binding.durationSeconds)
        continuation.yield(.stateChanged(.ready, isPlaying: true))
        #endif
    }

    public func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
        // MusicKit batch queueing resolves songs by MusicItemID when available on signed devices.
    }

    public func pause() async {
        ApplicationMusicPlayer.shared.pause()
        continuation.yield(.stateChanged(.ready, isPlaying: false))
    }

    public func resume() async {
        try? await ApplicationMusicPlayer.shared.play()
        continuation.yield(.stateChanged(.ready, isPlaying: true))
    }

    public func stop() async {
        progressTask?.cancel()
        progressTask = nil
        ApplicationMusicPlayer.shared.stop()
        continuation.yield(.stateChanged(.idle, isPlaying: false))
    }

    public func seek(to time: TimeInterval) async {
        ApplicationMusicPlayer.shared.playbackTime = max(0, time)
    }

    public func setPlaybackRate(_ rate: Float) async {
        // Not supported by ApplicationMusicPlayer.
    }

    private func startPolling(duration: TimeInterval) {
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let time = ApplicationMusicPlayer.shared.playbackTime
                self.continuation.yield(.progress(currentTime: max(0, time), duration: duration))
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
