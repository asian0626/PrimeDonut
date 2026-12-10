import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct KeychainStoreTests {
    @Test func inMemoryStoreSetGetOverwriteAndDelete() throws {
        let store = InMemoryKeychainStore()
        #expect(store.hasValue(.youtubeAPIKey) == false)
        #expect(try store.get(.youtubeAPIKey) == nil)

        try store.set("first-key", for: .youtubeAPIKey)
        #expect(store.hasValue(.youtubeAPIKey) == true)
        #expect(try store.get(.youtubeAPIKey) == "first-key")

        try store.set("second-key", for: .youtubeAPIKey)
        #expect(try store.get(.youtubeAPIKey) == "second-key")

        try store.delete(.youtubeAPIKey)
        #expect(store.hasValue(.youtubeAPIKey) == false)
        #expect(try store.get(.youtubeAPIKey) == nil)
    }

    @Test func systemKeychainStoreRoundTripWithIsolatedService() throws {
        let service = "com.personal.primedonut.tests.\(UUID().uuidString)"
        let store = KeychainStore(service: service)
        defer {
            for key in SecretKey.allCases {
                try? store.delete(key)
            }
        }

        try store.set("initial-secret", for: .spotifyClientID)
        #expect(try store.get(.spotifyClientID) == "initial-secret")

        // Overwrite exercises errSecDuplicateItem -> SecItemUpdate path
        try store.set("updated-secret", for: .spotifyClientID)
        #expect(try store.get(.spotifyClientID) == "updated-secret")
        #expect(store.hasValue(.spotifyClientID) == true)

        try store.delete(.spotifyClientID)
        #expect(try store.get(.spotifyClientID) == nil)
        #expect(store.hasValue(.spotifyClientID) == false)
    }
}
