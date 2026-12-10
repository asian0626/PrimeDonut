import Foundation
import Observation

public enum BackupError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case corruptedData

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "Unsupported backup schema version: \(version)."
        case .corruptedData:
            return "Backup JSON is invalid or corrupted."
        }
    }
}

public struct PrimeDonutBackupBundle: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var exportedAt: Date
    public var language: AppLanguage
    public var theme: ThemeConfig
    public var playerLayout: PlayerLayoutConfig
    public var lyricsStyle: LyricsStyleConfig
    public var audioQuality: AudioQualityTier
    public var preferPrimaryEngine: Bool
    public var preferredPrimaryPlatform: MusicPlatform?

    public init(
        schemaVersion: Int = currentSchemaVersion,
        exportedAt: Date = .now,
        language: AppLanguage,
        theme: ThemeConfig,
        playerLayout: PlayerLayoutConfig,
        lyricsStyle: LyricsStyleConfig,
        audioQuality: AudioQualityTier,
        preferPrimaryEngine: Bool,
        preferredPrimaryPlatform: MusicPlatform?
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.language = language
        self.theme = theme
        self.playerLayout = playerLayout
        self.lyricsStyle = lyricsStyle
        self.audioQuality = audioQuality
        self.preferPrimaryEngine = preferPrimaryEngine
        self.preferredPrimaryPlatform = preferredPrimaryPlatform
    }
}

@Observable
@MainActor
public final class ConfigStore {
    private static let storageKey = "PrimeDonut.ConfigStore.BundleV1"
    private let defaults: UserDefaults

    public var language: AppLanguage {
        didSet { persist() }
    }
    public var theme: ThemeConfig {
        didSet { persist() }
    }
    public var playerLayout: PlayerLayoutConfig {
        didSet { persist() }
    }
    public var lyricsStyle: LyricsStyleConfig {
        didSet { persist() }
    }
    public var audioQuality: AudioQualityTier {
        didSet { persist() }
    }
    public var preferPrimaryEngine: Bool {
        didSet { persist() }
    }
    public var preferredPrimaryPlatform: MusicPlatform? {
        didSet { persist() }
    }
    public var hasCompletedOnboarding: Bool {
        didSet {
            defaults.set(hasCompletedOnboarding, forKey: "PrimeDonut.HasCompletedOnboarding")
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.hasCompletedOnboarding = defaults.bool(forKey: "PrimeDonut.HasCompletedOnboarding")

        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? Self.decodeBundle(from: data) {
            self.language = decoded.language
            self.theme = decoded.theme.clamped()
            self.playerLayout = decoded.playerLayout.clamped()
            self.lyricsStyle = decoded.lyricsStyle.clamped()
            self.audioQuality = decoded.audioQuality
            self.preferPrimaryEngine = decoded.preferPrimaryEngine
            self.preferredPrimaryPlatform = decoded.preferredPrimaryPlatform
        } else {
            self.language = .system
            self.theme = ThemeConfig()
            self.playerLayout = PlayerLayoutConfig()
            self.lyricsStyle = LyricsStyleConfig()
            self.audioQuality = .exhigh
            self.preferPrimaryEngine = false
            self.preferredPrimaryPlatform = .appleMusic
        }
    }

    public func exportBackupData() throws -> Data {
        let bundle = PrimeDonutBackupBundle(
            schemaVersion: PrimeDonutBackupBundle.currentSchemaVersion,
            exportedAt: .now,
            language: language,
            theme: theme.clamped(),
            playerLayout: playerLayout.clamped(),
            lyricsStyle: lyricsStyle.clamped(),
            audioQuality: audioQuality,
            preferPrimaryEngine: preferPrimaryEngine,
            preferredPrimaryPlatform: preferredPrimaryPlatform
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(bundle)
    }

    public func importBackupData(_ data: Data) throws {
        let bundle = try Self.decodeBundle(from: data)
        guard bundle.schemaVersion == PrimeDonutBackupBundle.currentSchemaVersion else {
            throw BackupError.unsupportedSchemaVersion(bundle.schemaVersion)
        }

        language = bundle.language
        theme = bundle.theme.clamped()
        playerLayout = bundle.playerLayout.clamped()
        lyricsStyle = bundle.lyricsStyle.clamped()
        audioQuality = bundle.audioQuality
        preferPrimaryEngine = bundle.preferPrimaryEngine
        preferredPrimaryPlatform = bundle.preferredPrimaryPlatform
    }

    public func resetLayoutToDefault() {
        playerLayout = PlayerLayoutConfig()
    }

    private static func decodeBundle(from data: Data) throws -> PrimeDonutBackupBundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(PrimeDonutBackupBundle.self, from: data)
        } catch {
            throw BackupError.corruptedData
        }
    }

    private func persist() {
        if let data = try? exportBackupData() {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
