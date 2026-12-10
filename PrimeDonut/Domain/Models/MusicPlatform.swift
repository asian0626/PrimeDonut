import Foundation

public enum MusicPlatform: String, Codable, CaseIterable, Identifiable, Sendable {
    case appleMusic
    case spotify
    case youtubeMusic
    case netease
    case local

    public var id: String { rawValue }

    public var displayBadgeCode: String {
        switch self {
        case .appleMusic: return "AM"
        case .spotify: return "SP"
        case .youtubeMusic: return "YT"
        case .netease: return "NC"
        case .local: return "LC"
        }
    }

    public var isExternalStreaming: Bool {
        self != .local
    }
}
