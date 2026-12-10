import Foundation

public struct EngineCapabilities: OptionSet, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let playPauseSeek = EngineCapabilities(rawValue: 1 << 0)
    public static let variableSpeed = EngineCapabilities(rawValue: 1 << 1)
    public static let backgroundAudio = EngineCapabilities(rawValue: 1 << 2)
    public static let waveformEnvelope = EngineCapabilities(rawValue: 1 << 3)
    public static let offlineDownload = EngineCapabilities(rawValue: 1 << 4)
}
