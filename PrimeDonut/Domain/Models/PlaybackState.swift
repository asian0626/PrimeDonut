import Foundation

public enum LoopMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case sequential
    case repeatOne
    case shuffle

    public var id: String { rawValue }
}

public enum AudioQualityTier: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case higher
    case exhigh
    case lossless
    case hires

    public var id: String { rawValue }

    public var neteaseLevel: String {
        rawValue
    }
}

public enum BufferingState: Sendable, Equatable {
    case idle
    case loading
    case buffering
    case ready
    case failed(String)
}

public struct PlaybackState: Sendable, Equatable {
    public var currentTrackID: UUID?
    public var currentTitle: String
    public var currentArtist: String
    public var currentAlbum: String
    public var artworkURLString: String?
    public var activeEnginePlatform: MusicPlatform?
    public var activeCapabilities: EngineCapabilities
    public var isPlaying: Bool
    public var currentTime: TimeInterval
    public var duration: TimeInterval
    public var playbackRate: Float
    public var loopMode: LoopMode
    public var bufferingState: BufferingState
    public var errorMessage: String?

    public init(
        currentTrackID: UUID? = nil,
        currentTitle: String = "",
        currentArtist: String = "",
        currentAlbum: String = "",
        artworkURLString: String? = nil,
        activeEnginePlatform: MusicPlatform? = nil,
        activeCapabilities: EngineCapabilities = [.playPauseSeek],
        isPlaying: Bool = false,
        currentTime: TimeInterval = 0,
        duration: TimeInterval = 0,
        playbackRate: Float = 1.0,
        loopMode: LoopMode = .sequential,
        bufferingState: BufferingState = .idle,
        errorMessage: String? = nil
    ) {
        self.currentTrackID = currentTrackID
        self.currentTitle = currentTitle
        self.currentArtist = currentArtist
        self.currentAlbum = currentAlbum
        self.artworkURLString = artworkURLString
        self.activeEnginePlatform = activeEnginePlatform
        self.activeCapabilities = activeCapabilities
        self.isPlaying = isPlaying
        self.currentTime = currentTime
        self.duration = duration
        self.playbackRate = playbackRate
        self.loopMode = loopMode
        self.bufferingState = bufferingState
        self.errorMessage = errorMessage
    }
}
