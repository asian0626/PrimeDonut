import Foundation
import CryptoKit

public enum SpotifyAPIError: Error, LocalizedError, Equatable, Sendable {
    case apiError(status: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .apiError(let status, let message):
            return "Spotify HTTP \(status): \(message)"
        }
    }
}

public enum SpotifyAuthCallbackError: Error, LocalizedError, Equatable, Sendable {
    case remoteError(String)

    public var errorDescription: String? {
        switch self {
        case .remoteError(let code):
            if code.localizedCaseInsensitiveContains("INVALID_APP_ID") {
                return "Spotify returned INVALID_APP_ID: add Bundle ID 'com.personal.primedonut' under Bundle IDs in your Spotify Developer Dashboard."
            }
            return "Spotify authorization failed: \(code)"
        }
    }
}

public struct SpotifyAuthorizationRequest: Sendable, Equatable {
    public var url: URL
    public var appURL: URL
    public var codeVerifier: String
    public var state: String
}

public struct SpotifyConnectPlaybackSnapshot: Sendable, Equatable {
    public var trackID: String?
    public var progressSeconds: TimeInterval
    public var durationSeconds: TimeInterval
    public var isPlaying: Bool
}

public actor SpotifyProvider: MusicPlatformProvider {
    public nonisolated let platform: MusicPlatform = .spotify

    private static let scopes = [
        "app-remote-control",
        "streaming",
        "user-modify-playback-state",
        "user-read-playback-state",
        "user-read-currently-playing",
        "playlist-read-private",
        "playlist-read-collaborative",
        "user-library-read",
        "user-top-read",
        "user-read-recently-played"
    ].joined(separator: " ")

    private let keychain: KeychainStoring
    private let session: URLSession
    private var previewURLCache: [String: URL] = [:]

    public init(keychain: KeychainStoring, session: URLSession = .shared) {
        self.keychain = keychain
        self.session = session
    }

    public var isAuthenticated: Bool {
        keychain.hasValue(.spotifyAccessToken) || keychain.hasValue(.spotifyRefreshToken)
    }

    public func signOut() {
        try? keychain.delete(.spotifyAccessToken)
        try? keychain.delete(.spotifyRefreshToken)
        try? keychain.delete(.spotifyAppRemoteToken)
    }

    public func makeAuthorizationSession() throws -> SpotifyAuthorizationRequest {
        guard let clientID = try? keychain.get(.spotifyClientID),
              !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PlatformProviderError.notAuthenticated(.spotify)
        }
        let redirectURI = ((try? keychain.get(.spotifyRedirectURI))?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? "primedonut://spotify-callback"

        let codeVerifier = Self.generateCodeVerifier()
        let codeChallenge = Self.makeCodeChallenge(from: codeVerifier)
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")

        let commonItems: [URLQueryItem] = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes)
        ]

        var webComponents = URLComponents(string: "https://accounts.spotify.com/authorize")!
        webComponents.queryItems = commonItems + [
            URLQueryItem(name: "show_dialog", value: "true")
        ]

        var appComponents = URLComponents(string: "spotify-action://authorize")!
        appComponents.queryItems = commonItems + [
            URLQueryItem(name: "utm_source", value: "spotify-sdk"),
            URLQueryItem(name: "utm_medium", value: "ios-sdk"),
            URLQueryItem(name: "utm_campaign", value: "ios-sdk")
        ]

        guard let url = webComponents.url, let appURL = appComponents.url else {
            throw PlatformProviderError.invalidGatewayURL
        }

        try? keychain.set(codeVerifier, for: .spotifyPKCEVerifier)
        try? keychain.set(state, for: .spotifyPKCEState)

        return SpotifyAuthorizationRequest(url: url, appURL: appURL, codeVerifier: codeVerifier, state: state)
    }

    @discardableResult
    public func handleRedirectCallbackURL(_ callbackURL: URL) async throws -> Bool {
        let redirectURI = ((try? keychain.get(.spotifyRedirectURI))?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? "primedonut://spotify-callback"
        let expected = URLComponents(string: redirectURI)
        let expectedScheme = expected?.scheme?.lowercased() ?? "primedonut"
        let expectedHost = expected?.host?.lowercased()

        guard callbackURL.scheme?.lowercased() == expectedScheme,
              expectedHost == nil || callbackURL.host?.lowercased() == expectedHost else {
            return false
        }

        let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        if let remoteError = queryItems.first(where: { $0.name == "error" })?.value {
            let desc = queryItems.first(where: { $0.name == "error_description" })?.value
            let message = (desc?.isEmpty == false) ? "\(remoteError) (\(desc!))" : remoteError
            clearPendingPKCEState()
            throw SpotifyAuthCallbackError.remoteError(message)
        }

        if queryItems.first(where: { $0.name == "code" }) == nil,
           let fragment = components?.fragment,
           (fragment.contains("access_token=") || fragment.contains("error=")) {
            return false
        }

        guard let code = queryItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            clearPendingPKCEState()
            throw PlatformProviderError.notAuthenticated(.spotify)
        }

        if let expectedState = try? keychain.get(.spotifyPKCEState), !expectedState.isEmpty {
            let returnedState = queryItems.first(where: { $0.name == "state" })?.value
            if let returnedState, returnedState != expectedState {
                clearPendingPKCEState()
                throw PlatformProviderError.notAuthenticated(.spotify)
            }
        }

        guard let verifier = try? keychain.get(.spotifyPKCEVerifier), !verifier.isEmpty else {
            throw PlatformProviderError.notAuthenticated(.spotify)
        }

        clearPendingPKCEState()
        try await exchangeCode(code, codeVerifier: verifier)
        return true
    }

    private func clearPendingPKCEState() {
        try? keychain.delete(.spotifyPKCEVerifier)
        try? keychain.delete(.spotifyPKCEState)
    }

    public func exchangeCode(_ code: String, codeVerifier: String) async throws {
        guard let clientID = try? keychain.get(.spotifyClientID), !clientID.isEmpty else {
            throw PlatformProviderError.notAuthenticated(.spotify)
        }
        let redirectURI = ((try? keychain.get(.spotifyRedirectURI))?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 } ?? "primedonut://spotify-callback"

        let data = try await postForm(
            url: URL(string: "https://accounts.spotify.com/api/token")!,
            body: [
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": redirectURI,
                "client_id": clientID,
                "code_verifier": codeVerifier
            ]
        )
        let resp = try JSONDecoder().decode(TokenResponse.self, from: data)
        try keychain.set(resp.accessToken, for: .spotifyAccessToken)
        if let refresh = resp.refreshToken, !refresh.isEmpty {
            try keychain.set(refresh, for: .spotifyRefreshToken)
        }
    }

    public func fetchAccountProfile() async throws -> PlatformAccountProfile? {
        guard isAuthenticated else { return nil }
        let data = try await authorizedGET(path: "/v1/me")
        let profile = try JSONDecoder().decode(UserProfileResponse.self, from: data)
        return PlatformAccountProfile(
            platform: .spotify,
            userID: profile.id,
            nickname: profile.displayName ?? profile.id,
            avatarURLString: profile.images?.first?.url
        )
    }

    public func fetchPlaylists() async throws -> [RemotePlaylistDTO] {
        guard isAuthenticated else { throw PlatformProviderError.notAuthenticated(.spotify) }
        let data = try await authorizedGET(path: "/v1/me/playlists", query: ["limit": "50"])
        let resp = try JSONDecoder().decode(PlaylistsResponse.self, from: data)
        return resp.items.map {
            RemotePlaylistDTO(
                platform: .spotify,
                externalPlaylistID: $0.id,
                name: $0.name,
                summary: $0.description,
                coverURLString: $0.images?.first?.url
            )
        }
    }

    public func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO] {
        guard isAuthenticated else { throw PlatformProviderError.notAuthenticated(.spotify) }
        let data: Data
        do {
            data = try await authorizedGET(path: "/v1/playlists/\(externalPlaylistID)/items", query: ["limit": "50"])
        } catch let apiErr as SpotifyAPIError {
            if case .apiError(let status, _) = apiErr, status == 400 || status == 404 {
                data = try await authorizedGET(path: "/v1/playlists/\(externalPlaylistID)/tracks", query: ["limit": "50"])
            } else {
                throw apiErr
            }
        } catch let provErr as PlatformProviderError {
            if provErr == .httpError(400) || provErr == .httpError(404) {
                data = try await authorizedGET(path: "/v1/playlists/\(externalPlaylistID)/tracks", query: ["limit": "50"])
            } else {
                throw provErr
            }
        }
        let resp = try JSONDecoder().decode(PlaylistTracksResponse.self, from: data)
        return resp.items.compactMap { entry -> RemoteTrackDTO? in
            guard let track = entry.resolvedTrack else { return nil }
            return mapAndCacheTrack(track)
        }
    }

    public func fetchRecommendations(limit: Int = 20) async throws -> [RemoteTrackDTO] {
        if isAuthenticated,
           let data = try? await authorizedGET(path: "/v1/me/top/tracks", query: ["limit": String(min(max(limit, 1), 20))]),
           let resp = try? JSONDecoder().decode(TopTracksResponse.self, from: data),
           !resp.items.isEmpty {
            return resp.items.map(mapAndCacheTrack)
        }
        return try await searchTracks(query: "Top Hits", limit: min(max(limit, 1), 10))
    }

    public func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let targetTotal = min(max(limit, 1), 20)
        let firstLimit = min(targetTotal, 10)

        let page1Data = try await bearerGET(
            path: "/v1/search",
            query: ["q": trimmed, "type": "track", "limit": String(firstLimit), "offset": "0"]
        )
        let page1Resp = try JSONDecoder().decode(SearchTracksResponse.self, from: page1Data)
        var tracks = (page1Resp.tracks?.items ?? []).map(mapAndCacheTrack)

        if targetTotal > 10 && tracks.count == 10 {
            let secondLimit = min(targetTotal - 10, 10)
            if let page2Data = try? await bearerGET(
                path: "/v1/search",
                query: ["q": trimmed, "type": "track", "limit": String(secondLimit), "offset": "10"]
            ),
               let page2Resp = try? JSONDecoder().decode(SearchTracksResponse.self, from: page2Data) {
                tracks.append(contentsOf: (page2Resp.tracks?.items ?? []).map(mapAndCacheTrack))
            }
        }
        return tracks
    }

    public func searchPlaylists(query: String, limit: Int = 10) async throws -> [RemotePlaylistDTO] {
        let effectiveQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Today Top" : query
        let clampedLimit = String(min(max(limit, 1), 10))
        let data = try await bearerGET(
            path: "/v1/search",
            query: ["q": effectiveQuery, "type": "playlist", "limit": clampedLimit]
        )
        let resp = try JSONDecoder().decode(SearchPlaylistsResponse.self, from: data)
        return (resp.playlists?.items ?? []).compactMap { item -> RemotePlaylistDTO? in
            guard let item else { return nil }
            return RemotePlaylistDTO(
                platform: .spotify,
                externalPlaylistID: item.id,
                name: item.name,
                summary: item.description,
                coverURLString: item.images?.first?.url
            )
        }
    }

    public func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL? {
        if let cached = previewURLCache[externalTrackID] {
            return cached
        }
        guard let data = try? await bearerGET(path: "/v1/tracks/\(externalTrackID)"),
              let track = try? JSONDecoder().decode(TrackDTO.self, from: data),
              let preview = track.previewUrl,
              let url = URL(string: preview) else {
            return nil
        }
        previewURLCache[externalTrackID] = url
        return url
    }

    public func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument? {
        nil
    }

    // MARK: - Spotify Connect Web API Playback Control

    public func startConnectPlayback(trackID: String, positionMs: Int) async -> Bool {
        guard isAuthenticated else { return false }
        let cleanID = trackID.hasPrefix("spotify:track:")
            ? String(trackID.dropFirst("spotify:track:".count))
            : trackID
        guard !cleanID.isEmpty else { return false }

        let payload: [String: Any] = [
            "uris": ["spotify:track:\(cleanID)"],
            "position_ms": max(0, positionMs)
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return false
        }

        if let (_, status) = try? await authorizedCommand(
            method: "PUT",
            path: "/v1/me/player/play",
            jsonBody: bodyData
        ), (200...204).contains(status) {
            return true
        }

        // If 404 (no active device), query available devices and target the active or first available one.
        guard let (devicesData, devStatus) = try? await authorizedCommand(method: "GET", path: "/v1/me/player/devices"),
              (200...299).contains(devStatus),
              let devicesResp = try? JSONDecoder().decode(DevicesResponse.self, from: devicesData),
              let targetDeviceID = (devicesResp.devices.first(where: \.isActive) ?? devicesResp.devices.first)?.id,
              !targetDeviceID.isEmpty else {
            return false
        }

        guard let (_, retryStatus) = try? await authorizedCommand(
            method: "PUT",
            path: "/v1/me/player/play",
            query: ["device_id": targetDeviceID],
            jsonBody: bodyData
        ) else {
            return false
        }
        return (200...204).contains(retryStatus)
    }

    public func pauseConnectPlayback() async -> Bool {
        guard isAuthenticated,
              let (_, status) = try? await authorizedCommand(method: "PUT", path: "/v1/me/player/pause") else {
            return false
        }
        return (200...204).contains(status)
    }

    public func resumeConnectPlayback() async -> Bool {
        guard isAuthenticated,
              let (_, status) = try? await authorizedCommand(method: "PUT", path: "/v1/me/player/play") else {
            return false
        }
        return (200...204).contains(status)
    }

    public func seekConnectPlayback(positionMs: Int) async -> Bool {
        guard isAuthenticated,
              let (_, status) = try? await authorizedCommand(
                method: "PUT",
                path: "/v1/me/player/seek",
                query: ["position_ms": String(max(0, positionMs))]
              ) else {
            return false
        }
        return (200...204).contains(status)
    }

    public func fetchConnectPlaybackState() async -> SpotifyConnectPlaybackSnapshot? {
        guard isAuthenticated,
              let (data, status) = try? await authorizedCommand(method: "GET", path: "/v1/me/player"),
              status == 200,
              let decoded = try? JSONDecoder().decode(ConnectPlayerResponse.self, from: data) else {
            return nil
        }
        let durationSeconds = Double(decoded.item?.durationMs ?? 0) / 1000.0
        let progressSeconds = Double(max(0, decoded.progressMs ?? 0)) / 1000.0
        return SpotifyConnectPlaybackSnapshot(
            trackID: decoded.item?.id,
            progressSeconds: progressSeconds,
            durationSeconds: durationSeconds,
            isPlaying: decoded.isPlaying ?? false
        )
    }

    // MARK: - PKCE & Auth Helpers

    internal static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URLEncode(Data(bytes))
    }

    internal static func makeCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func authorizedGET(path: String, query: [String: String] = [:]) async throws -> Data {
        guard let access = try? keychain.get(.spotifyAccessToken), !access.isEmpty else {
            return try await refreshUserTokenAndRetry(path: path, query: query)
        }
        do {
            return try await performAPIRequest(path: path, query: query, bearerToken: access)
        } catch PlatformProviderError.notAuthenticated(.spotify) {
            return try await refreshUserTokenAndRetry(path: path, query: query)
        }
    }

    private func bearerGET(path: String, query: [String: String] = [:]) async throws -> Data {
        if let userToken = try? keychain.get(.spotifyAccessToken), !userToken.isEmpty {
            do {
                return try await performAPIRequest(path: path, query: query, bearerToken: userToken)
            } catch PlatformProviderError.notAuthenticated(.spotify) {
                if let refreshed = try? await refreshUserToken() {
                    return try await performAPIRequest(path: path, query: query, bearerToken: refreshed)
                }
            }
        }
        let appToken = try await fetchClientCredentialsToken()
        return try await performAPIRequest(path: path, query: query, bearerToken: appToken)
    }

    private func refreshUserTokenAndRetry(path: String, query: [String: String]) async throws -> Data {
        let token = try await refreshUserToken()
        return try await performAPIRequest(path: path, query: query, bearerToken: token)
    }

    private func authorizedCommand(
        method: String,
        path: String,
        query: [String: String] = [:],
        jsonBody: Data? = nil
    ) async throws -> (Data, Int) {
        let initialToken: String
        if let access = try? keychain.get(.spotifyAccessToken), !access.isEmpty {
            initialToken = access
        } else {
            initialToken = try await refreshUserToken()
        }

        let firstResult = try await executeCommand(
            method: method,
            path: path,
            query: query,
            jsonBody: jsonBody,
            bearerToken: initialToken
        )
        if firstResult.1 == 401 {
            let refreshed = try await refreshUserToken()
            return try await executeCommand(
                method: method,
                path: path,
                query: query,
                jsonBody: jsonBody,
                bearerToken: refreshed
            )
        }
        return firstResult
    }

    private func executeCommand(
        method: String,
        path: String,
        query: [String: String],
        jsonBody: Data?,
        bearerToken: String
    ) async throws -> (Data, Int) {
        var components = URLComponents(string: "https://api.spotify.com\(path)")!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw PlatformProviderError.invalidGatewayURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 12
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        if let jsonBody {
            request.httpBody = jsonBody
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PlatformProviderError.decodingFailed
        }
        return (data, http.statusCode)
    }

    private func refreshUserToken() async throws -> String {
        guard let refresh = try? keychain.get(.spotifyRefreshToken), !refresh.isEmpty,
              let clientID = try? keychain.get(.spotifyClientID), !clientID.isEmpty else {
            throw PlatformProviderError.notAuthenticated(.spotify)
        }
        let data = try await postForm(
            url: URL(string: "https://accounts.spotify.com/api/token")!,
            body: [
                "grant_type": "refresh_token",
                "refresh_token": refresh,
                "client_id": clientID
            ]
        )
        let resp = try JSONDecoder().decode(TokenResponse.self, from: data)
        try keychain.set(resp.accessToken, for: .spotifyAccessToken)
        if let nextRefresh = resp.refreshToken, !nextRefresh.isEmpty {
            try keychain.set(nextRefresh, for: .spotifyRefreshToken)
        }
        return resp.accessToken
    }

    private func fetchClientCredentialsToken() async throws -> String {
        guard let clientID = try? keychain.get(.spotifyClientID), !clientID.isEmpty,
              let clientSecret = try? keychain.get(.spotifyClientSecret), !clientSecret.isEmpty else {
            throw PlatformProviderError.notAuthenticated(.spotify)
        }
        let data = try await postForm(
            url: URL(string: "https://accounts.spotify.com/api/token")!,
            body: [
                "grant_type": "client_credentials",
                "client_id": clientID,
                "client_secret": clientSecret
            ]
        )
        let resp = try JSONDecoder().decode(TokenResponse.self, from: data)
        return resp.accessToken
    }

    private func performAPIRequest(
        path: String,
        query: [String: String],
        bearerToken: String
    ) async throws -> Data {
        var components = URLComponents(string: "https://api.spotify.com\(path)")!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw PlatformProviderError.invalidGatewayURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PlatformProviderError.decodingFailed
        }
        if http.statusCode == 401 {
            throw PlatformProviderError.notAuthenticated(.spotify)
        }
        guard (200...299).contains(http.statusCode) else {
            throw decodeSpotifyHTTPError(statusCode: http.statusCode, data: data)
        }
        return data
    }

    private func postForm(url: URL, body: [String: String]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        var components = URLComponents()
        components.queryItems = body.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PlatformProviderError.decodingFailed
        }
        if http.statusCode == 401 {
            throw PlatformProviderError.notAuthenticated(.spotify)
        }
        guard (200...299).contains(http.statusCode) else {
            throw decodeSpotifyHTTPError(statusCode: http.statusCode, data: data)
        }
        return data
    }

    private func decodeSpotifyHTTPError(statusCode: Int, data: Data) -> Error {
        if let wrapped = try? JSONDecoder().decode(SpotifyWrappedErrorResponse.self, from: data) {
            return SpotifyAPIError.apiError(status: wrapped.error.status ?? statusCode, message: wrapped.error.message)
        }
        if let oauthErr = try? JSONDecoder().decode(OAuthErrorResponse.self, from: data),
           let code = oauthErr.error {
            let text = oauthErr.errorDescription?.isEmpty == false ? "\(code) (\(oauthErr.errorDescription!))" : code
            return SpotifyAPIError.apiError(status: statusCode, message: text)
        }
        return PlatformProviderError.httpError(statusCode)
    }

    private func mapAndCacheTrack(_ track: TrackDTO) -> RemoteTrackDTO {
        if let preview = track.previewUrl, let url = URL(string: preview) {
            previewURLCache[track.id] = url
        }
        let artistNames = track.artists.map(\.name).joined(separator: ", ")
        return RemoteTrackDTO(
            platform: .spotify,
            externalTrackID: track.id,
            title: track.name,
            artist: artistNames,
            album: track.album?.name ?? "",
            durationSeconds: Double(track.durationMs ?? 0) / 1000.0,
            isrc: track.externalIds?.isrc,
            artworkURLString: track.album?.images?.first?.url,
            streamURLString: track.previewUrl
        )
    }

    // MARK: - DTOs

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
        }
    }

    private struct ImageDTO: Decodable { let url: String }

    private struct UserProfileResponse: Decodable {
        let id: String
        let displayName: String?
        let images: [ImageDTO]?

        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
            case images
        }
    }

    private struct PlaylistItemDTO: Decodable {
        let id: String
        let name: String
        let description: String?
        let images: [ImageDTO]?
    }

    private struct PlaylistsResponse: Decodable {
        let items: [PlaylistItemDTO]
    }

    private struct TrackDTO: Decodable {
        struct Artist: Decodable { let name: String }
        struct Album: Decodable {
            let name: String?
            let images: [ImageDTO]?
        }
        struct ExternalIDs: Decodable { let isrc: String? }

        let id: String
        let name: String
        let artists: [Artist]
        let album: Album?
        let durationMs: Int?
        let previewUrl: String?
        let externalIds: ExternalIDs?

        enum CodingKeys: String, CodingKey {
            case id, name, artists, album
            case durationMs = "duration_ms"
            case previewUrl = "preview_url"
            case externalIds = "external_ids"
        }
    }

    private struct SpotifyWrappedErrorResponse: Decodable {
        struct Body: Decodable {
            let status: Int?
            let message: String
        }
        let error: Body
    }

    private struct OAuthErrorResponse: Decodable {
        let error: String?
        let errorDescription: String?

        enum CodingKeys: String, CodingKey {
            case error
            case errorDescription = "error_description"
        }
    }

    private struct PlaylistTracksResponse: Decodable {
        struct Entry: Decodable {
            let track: TrackDTO?
            let item: TrackDTO?

            var resolvedTrack: TrackDTO? { item ?? track }
        }
        let items: [Entry]
    }

    private struct TopTracksResponse: Decodable {
        let items: [TrackDTO]
    }

    private struct SearchTracksResponse: Decodable {
        struct Body: Decodable { let items: [TrackDTO] }
        let tracks: Body?
    }

    private struct SearchPlaylistsResponse: Decodable {
        struct Body: Decodable { let items: [PlaylistItemDTO?] }
        let playlists: Body?
    }

    private struct DevicesResponse: Decodable {
        struct DeviceDTO: Decodable {
            let id: String?
            let isActive: Bool
            enum CodingKeys: String, CodingKey {
                case id
                case isActive = "is_active"
            }
        }
        let devices: [DeviceDTO]
    }

    private struct ConnectPlayerResponse: Decodable {
        let isPlaying: Bool?
        let progressMs: Int?
        let item: TrackDTO?
        enum CodingKeys: String, CodingKey {
            case isPlaying = "is_playing"
            case progressMs = "progress_ms"
            case item
        }
    }
}
