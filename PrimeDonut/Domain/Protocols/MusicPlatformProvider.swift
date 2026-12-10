import Foundation

public enum PlatformProviderError: Error, LocalizedError, Equatable, Sendable {
    case missingGatewayURL
    case invalidGatewayURL
    case notAuthenticated(MusicPlatform)
    case httpError(Int)
    case simulatorUnsupported(MusicPlatform)
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .missingGatewayURL:
            return "NetEase API Gateway URL is not configured."
        case .invalidGatewayURL:
            return "The configured Gateway URL is invalid."
        case .notAuthenticated(let platform):
            return "\(platform.rawValue) is not authenticated."
        case .httpError(let code):
            return "Remote service returned HTTP \(code)."
        case .simulatorUnsupported(let platform):
            return "\(platform.rawValue) requires a signed physical device."
        case .decodingFailed:
            return "Failed to parse remote API response."
        }
    }
}

public struct PlatformAccountProfile: Sendable, Equatable {
    public var platform: MusicPlatform
    public var userID: String
    public var nickname: String
    public var avatarURLString: String?

    public init(
        platform: MusicPlatform,
        userID: String,
        nickname: String,
        avatarURLString: String? = nil
    ) {
        self.platform = platform
        self.userID = userID
        self.nickname = nickname
        self.avatarURLString = avatarURLString
    }
}

public protocol MusicPlatformProvider: Sendable {
    var platform: MusicPlatform { get }
    var isAuthenticated: Bool { get async }
    func fetchPlaylists() async throws -> [RemotePlaylistDTO]
    func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO]
    func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO]
    func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL?
    func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument?
}
