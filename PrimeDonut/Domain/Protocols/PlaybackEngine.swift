import Foundation

public enum EngineEvent: Sendable, Equatable {
    case stateChanged(BufferingState, isPlaying: Bool)
    case progress(currentTime: TimeInterval, duration: TimeInterval)
    case didAdvanceToQueuedItem(externalTrackID: String?)
    case didFinishTrack
}

public protocol PlaybackEngine: AnyObject, Sendable {
    var platform: MusicPlatform { get }
    var capabilities: EngineCapabilities { get }
    var requiresDirectStreamURL: Bool { get }
    var events: AsyncStream<EngineEvent> { get }

    func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws
    func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async
    func pause() async
    func resume() async
    func stop() async
    func seek(to time: TimeInterval) async
    func setPlaybackRate(_ rate: Float) async
}

public extension PlaybackEngine {
    var requiresDirectStreamURL: Bool { false }
}
