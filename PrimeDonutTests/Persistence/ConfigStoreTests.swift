import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

@MainActor
struct ConfigStoreTests {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.personal.primedonut.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @Test func backupRoundTripPreservesAllDIYSettingsAndExcludesSecrets() throws {
        let defaults1 = makeIsolatedDefaults()
        let store1 = ConfigStore(defaults: defaults1)
        store1.language = .ja
        store1.theme.accentPreset = .cyberCyan
        store1.theme.surfaceStyle = .crystalClear
        store1.theme.progressBarStyle = .aurora
        store1.theme.globalWallpaperSync = true
        store1.lyricsStyle.pitchDegrees = 18
        store1.lyricsStyle.yawDegrees = -12
        store1.lyricsStyle.blurStartDistance = 2
        store1.lyricsStyle.keepCustomColors = true
        store1.audioQuality = .lossless
        store1.preferPrimaryEngine = true
        store1.preferredPrimaryPlatform = .appleMusic

        let data = try store1.exportBackupData()
        let jsonString = String(data: data, encoding: .utf8) ?? ""
        #expect(!jsonString.contains("spotifyClientSecret"))
        #expect(!jsonString.contains("youtubeAPIKey"))
        #expect(!jsonString.contains("neteaseCookie"))

        let defaults2 = makeIsolatedDefaults()
        let store2 = ConfigStore(defaults: defaults2)
        try store2.importBackupData(data)

        #expect(store2.language == .ja)
        #expect(store2.theme.accentPreset == .cyberCyan)
        #expect(store2.theme.surfaceStyle == .crystalClear)
        #expect(store2.theme.progressBarStyle == .aurora)
        #expect(store2.theme.globalWallpaperSync == true)
        #expect(store2.lyricsStyle.pitchDegrees == 18)
        #expect(store2.lyricsStyle.yawDegrees == -12)
        #expect(store2.lyricsStyle.blurStartDistance == 2)
        #expect(store2.lyricsStyle.keepCustomColors == true)
        #expect(store2.audioQuality == .lossless)
        #expect(store2.preferPrimaryEngine == true)
        #expect(store2.preferredPrimaryPlatform == .appleMusic)
    }

    @Test func unsupportedSchemaVersionThrowsAndLeavesStoreUnchanged() throws {
        let defaults = makeIsolatedDefaults()
        let store = ConfigStore(defaults: defaults)
        store.theme.accentPreset = .sakuraPink

        let invalidBundle = PrimeDonutBackupBundle(
            schemaVersion: 99,
            exportedAt: .now,
            language: .en,
            theme: ThemeConfig(accentPreset: .emeraldGreen),
            playerLayout: PlayerLayoutConfig(),
            lyricsStyle: LyricsStyleConfig(),
            audioQuality: .standard,
            preferPrimaryEngine: false,
            preferredPrimaryPlatform: nil
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(invalidBundle)

        #expect(throws: BackupError.unsupportedSchemaVersion(99)) {
            try store.importBackupData(data)
        }
        #expect(store.theme.accentPreset == .sakuraPink)
    }

    @Test func outOfBoundsLayoutValuesAreClampedOnImport() throws {
        let defaults = makeIsolatedDefaults()
        let store = ConfigStore(defaults: defaults)

        var badLayout = PlayerLayoutConfig()
        badLayout.controlsTransform = ElementTransform(offsetX: -999, offsetY: 50000, scale: -2.0)
        badLayout.progressTransform = ElementTransform(offsetX: 999, offsetY: -999, scale: 9.0)

        var badLyrics = LyricsStyleConfig()
        badLyrics.blurStartDistance = 12
        badLyrics.pitchDegrees = 90
        badLyrics.yawDegrees = -90

        let bundle = PrimeDonutBackupBundle(
            schemaVersion: PrimeDonutBackupBundle.currentSchemaVersion,
            exportedAt: .now,
            language: .zhHant,
            theme: ThemeConfig(),
            playerLayout: badLayout,
            lyricsStyle: badLyrics,
            audioQuality: .exhigh,
            preferPrimaryEngine: false,
            preferredPrimaryPlatform: nil
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(bundle)

        try store.importBackupData(data)

        #expect(store.playerLayout.controlsTransform.scale == 0.6)
        #expect(store.playerLayout.controlsTransform.offsetX == -160)
        #expect(store.playerLayout.controlsTransform.offsetY == 160)
        #expect(store.playerLayout.progressTransform.scale == 1.5)
        #expect(store.playerLayout.progressTransform.offsetX == 160)
        #expect(store.playerLayout.progressTransform.offsetY == -160)
        #expect(store.lyricsStyle.blurStartDistance == 4)
        #expect(store.lyricsStyle.pitchDegrees == 35)
        #expect(store.lyricsStyle.yawDegrees == -35)
    }
}
