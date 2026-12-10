import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct SecretsBootstrapTests {
    @Test func importPopulatesEmptySlotsOnly() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let plistURL = tempDir.appendingPathComponent("Secrets.local.plist")
        let dict: [String: String] = [
            SecretKey.youtubeAPIKey.plistKey: "yt-from-plist",
            SecretKey.spotifyClientID.plistKey: "sp-from-plist",
            SecretKey.spotifyClientSecret.plistKey: "",
            SecretKey.neteaseGatewayBaseURL.plistKey: "http://localhost:3000"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: plistURL)

        let store = InMemoryKeychainStore()
        // Pre-existing manual override must NOT be overwritten by plist
        try store.set("manual-yt-override", for: .youtubeAPIKey)

        SecretsBootstrap.importLocalPlistIfNeeded(fromURL: plistURL, into: store)

        #expect(try store.get(.youtubeAPIKey) == "manual-yt-override")
        #expect(try store.get(.spotifyClientID) == "sp-from-plist")
        #expect(try store.get(.spotifyClientSecret) == nil)
        #expect(try store.get(.neteaseGatewayBaseURL) == "http://localhost:3000")
    }
}

extension SecretsBootstrapTests {
    @Test func syncBundledPlistOverwritesKeychainWhenPlistHashChangesAndClearsStaleSpotifyTokens() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "com.personal.primedonut.secrets.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let plistURL = tempDir.appendingPathComponent("Secrets.local.plist")
        let store = InMemoryKeychainStore()
        try store.set("old-client-id", for: .spotifyClientID)
        try store.set("old-access-token", for: .spotifyAccessToken)
        try store.set("old-refresh-token", for: .spotifyRefreshToken)

        let updatedDict: [String: String] = [
            SecretKey.spotifyClientID.plistKey: "new-client-id",
            SecretKey.spotifyClientSecret.plistKey: "new-client-secret",
            SecretKey.spotifyRedirectURI.plistKey: "primedonut://spotify-callback"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: updatedDict, format: .xml, options: 0)
        try data.write(to: plistURL)

        SecretsBootstrap.syncBundledPlistChangesIfNeeded(fromURL: plistURL, into: store, defaults: defaults)

        #expect(try store.get(.spotifyClientID) == "new-client-id")
        #expect(try store.get(.spotifyClientSecret) == "new-client-secret")
        #expect(try store.get(.spotifyAccessToken) == nil)
        #expect(try store.get(.spotifyRefreshToken) == nil)

        // When hash is unchanged on next launch, newer in-app tokens stay untouched
        try store.set("fresh-user-token", for: .spotifyAccessToken)
        SecretsBootstrap.syncBundledPlistChangesIfNeeded(fromURL: plistURL, into: store, defaults: defaults)
        #expect(try store.get(.spotifyAccessToken) == "fresh-user-token")
    }
}
