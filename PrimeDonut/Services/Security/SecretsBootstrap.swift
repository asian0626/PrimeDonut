import Foundation
import CryptoKit

public struct SecretsBootstrap: Sendable {
    private static let plistDigestKey = "PrimeDonut.SecretsLocalPlistSHA256"

    public static func importLocalPlistIfNeeded(
        from bundle: Bundle = .main,
        into store: KeychainStoring
    ) {
        guard let url = bundle.url(forResource: "Secrets.local", withExtension: "plist") else {
            return
        }
        importLocalPlistIfNeeded(fromURL: url, into: store)
    }

    public static func importLocalPlistIfNeeded(
        fromURL url: URL,
        into store: KeychainStoring
    ) {
        guard let raw = readPlistDictionary(at: url) else {
            return
        }

        for key in SecretKey.allCases {
            guard !store.hasValue(key),
                  let trimmed = nonEmptyString(for: key, in: raw)
            else {
                continue
            }
            try? store.set(trimmed, for: key)
        }
    }

    public static func syncBundledPlistChangesIfNeeded(
        from bundle: Bundle = .main,
        into store: KeychainStoring,
        defaults: UserDefaults = .standard
    ) {
        guard let url = bundle.url(forResource: "Secrets.local", withExtension: "plist") else {
            return
        }
        syncBundledPlistChangesIfNeeded(fromURL: url, into: store, defaults: defaults)
    }

    public static func syncBundledPlistChangesIfNeeded(
        fromURL url: URL,
        into store: KeychainStoring,
        defaults: UserDefaults = .standard
    ) {
        guard let data = try? Data(contentsOf: url),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else {
            return
        }

        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if defaults.string(forKey: plistDigestKey) == digest {
            return
        }

        if let nextClientID = nonEmptyString(for: .spotifyClientID, in: raw) {
            let previousClientID = try? store.get(.spotifyClientID)
            if previousClientID != nextClientID {
                try? store.delete(.spotifyAccessToken)
                try? store.delete(.spotifyRefreshToken)
                try? store.delete(.spotifyPKCEVerifier)
                try? store.delete(.spotifyPKCEState)
            }
        }

        for key in SecretKey.allCases {
            guard let trimmed = nonEmptyString(for: key, in: raw) else {
                continue
            }
            try? store.set(trimmed, for: key)
        }

        defaults.set(digest, forKey: plistDigestKey)
    }

    public static func maskedSummary(for value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        if value.count <= 8 {
            return String(repeating: "•", count: value.count)
        }
        let prefix = value.prefix(4)
        let suffix = value.suffix(4)
        return "\(prefix)••••\(suffix)"
    }

    private static func readPlistDictionary(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else {
            return nil
        }
        return raw
    }

    private static func nonEmptyString(for key: SecretKey, in raw: [String: Any]) -> String? {
        guard let candidate = raw[key.plistKey] as? String else { return nil }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
