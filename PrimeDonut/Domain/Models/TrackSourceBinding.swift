import Foundation

public struct TrackSourceBinding: Codable, Hashable, Identifiable, Sendable {
    public var id: String { "\(platform.rawValue):\(externalTrackID)" }
    public var platform: MusicPlatform
    public var externalTrackID: String
    public var streamURLString: String?
    public var isrc: String?
    public var durationSeconds: Double
    public var confidence: Double

    public init(
        platform: MusicPlatform,
        externalTrackID: String,
        streamURLString: String? = nil,
        isrc: String? = nil,
        durationSeconds: Double,
        confidence: Double = 1.0
    ) {
        self.platform = platform
        self.externalTrackID = externalTrackID
        self.streamURLString = streamURLString
        self.isrc = isrc
        self.durationSeconds = durationSeconds
        self.confidence = confidence
    }
}
