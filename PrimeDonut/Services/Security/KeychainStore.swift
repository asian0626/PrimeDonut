import Foundation
import Security

public enum SecretKey: String, CaseIterable, Sendable {
    case youtubeAPIKey = "YOUTUBE_API_KEY"
    case googleOAuthClientID = "GOOGLE_OAUTH_IOS_CLIENT_ID"
    case spotifyClientID = "SPOTIFY_CLIENT_ID"
    case spotifyClientSecret = "SPOTIFY_CLIENT_SECRET"
    case spotifyRedirectURI = "SPOTIFY_REDIRECT_URI"
    case neteaseGatewayBaseURL = "NETEASE_GATEWAY_BASE_URL"
    case neteaseCookie = "NETEASE_COOKIE"
    case spotifyAccessToken = "SPOTIFY_ACCESS_TOKEN"
    case spotifyRefreshToken = "SPOTIFY_REFRESH_TOKEN"
    case spotifyPKCEVerifier = "SPOTIFY_PKCE_VERIFIER"
    case spotifyPKCEState = "SPOTIFY_PKCE_STATE"
    case spotifyAppRemoteToken = "SPOTIFY_APP_REMOTE_TOKEN"
    case youtubeAccessToken = "YOUTUBE_ACCESS_TOKEN"
    case youtubeCookie = "YOUTUBE_COOKIE"

    public var plistKey: String { rawValue }
}

public enum KeychainError: Error, LocalizedError, Equatable, Sendable {
    case encodingFailed
    case decodingFailed
    case osStatus(Int32)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Failed to encode secret string as UTF-8."
        case .decodingFailed:
            return "Failed to decode secret bytes as UTF-8."
        case .osStatus(let status):
            return "Keychain operation failed with OSStatus \(status)."
        }
    }
}

public protocol KeychainStoring: Sendable {
    func set(_ value: String, for key: SecretKey) throws
    func get(_ key: SecretKey) throws -> String?
    func delete(_ key: SecretKey) throws
    func hasValue(_ key: SecretKey) -> Bool
}

public final class KeychainStore: KeychainStoring, @unchecked Sendable {
    private let service: String
    private let lock = NSLock()

    public init(service: String = "com.personal.primedonut.secrets") {
        self.service = service
    }

    public func set(_ value: String, for key: SecretKey) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        lock.lock()
        defer { lock.unlock() }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return
        }

        if addStatus == errSecDuplicateItem {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw KeychainError.osStatus(updateStatus)
            }
            return
        }

        throw KeychainError.osStatus(addStatus)
    }

    public func get(_ key: SecretKey) throws -> String? {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.osStatus(status)
        }
        guard let data = result as? Data, let string = String(data: data, encoding: .utf8) else {
            throw KeychainError.decodingFailed
        }
        return string
    }

    public func delete(_ key: SecretKey) throws {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.osStatus(status)
        }
    }

    public func hasValue(_ key: SecretKey) -> Bool {
        guard let val = try? get(key) else { return false }
        return !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public final class InMemoryKeychainStore: KeychainStoring, @unchecked Sendable {
    private var storage: [SecretKey: String] = [:]
    private let lock = NSLock()

    public init(initialValues: [SecretKey: String] = [:]) {
        self.storage = initialValues
    }

    public func set(_ value: String, for key: SecretKey) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = value
    }

    public func get(_ key: SecretKey) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func delete(_ key: SecretKey) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key)
    }

    public func hasValue(_ key: SecretKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let val = storage[key] else { return false }
        return !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
