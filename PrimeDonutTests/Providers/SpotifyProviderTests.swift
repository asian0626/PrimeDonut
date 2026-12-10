import Testing
import Foundation
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

@Suite(.serialized)
struct SpotifyProviderTests {
    private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let handler = Self.handler else {
                client?.urlProtocol(self, didFailWithError: URLError(.unknown))
                return
            }
            do {
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    @Test func buildsPKCEAuthorizationURLAndAppSwitchCallback() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .spotifyClientID: "test-client-id",
            .spotifyRedirectURI: "primedonut://spotify-callback"
        ])
        let provider = SpotifyProvider(keychain: keychain, session: makeSession())
        let req = try await provider.makeAuthorizationSession()
        let components = try #require(URLComponents(url: req.url, resolvingAgainstBaseURL: false))
        #expect(components.host == "accounts.spotify.com")
        #expect(components.queryItems?.first(where: { $0.name == "client_id" })?.value == "test-client-id")
        #expect(components.queryItems?.first(where: { $0.name == "code_challenge_method" })?.value == "S256")
        #expect(!req.codeVerifier.isEmpty)

        let appComponents = try #require(URLComponents(url: req.appURL, resolvingAgainstBaseURL: false))
        #expect(appComponents.scheme == "spotify-action")
        #expect(appComponents.host == "authorize")
        #expect(appComponents.queryItems?.first(where: { $0.name == "code_challenge_method" })?.value == "S256")
        #expect(try keychain.get(.spotifyPKCEVerifier) == req.codeVerifier)
        #expect(try keychain.get(.spotifyPKCEState) == req.state)

        MockURLProtocol.handler = { request in
            let url = request.url!
            let payload = #"{"access_token":"app_switch_token","refresh_token":"app_switch_refresh"}"#
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload.data(using: .utf8)!)
        }

        let unrelated = try await provider.handleRedirectCallbackURL(URL(string: "https://example.com/other")!)
        #expect(unrelated == false)

        let handled = try await provider.handleRedirectCallbackURL(
            URL(string: "primedonut://spotify-callback?code=app_code_123&state=\(req.state)")!
        )
        #expect(handled == true)
        #expect(try keychain.get(.spotifyAccessToken) == "app_switch_token")
        #expect(try keychain.get(.spotifyRefreshToken) == "app_switch_refresh")
        #expect(try keychain.get(.spotifyPKCEVerifier) == nil)
        #expect(try keychain.get(.spotifyPKCEState) == nil)
    }

    @Test func exchangesCodeFetchesProfilePlaylistsAndTracks() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .spotifyClientID: "test-client-id",
            .spotifyRedirectURI: "primedonut://spotify-callback"
        ])
        MockURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path
            let payload: String
            if path == "/api/token" {
                payload = #"{"access_token":"sp_access_1","refresh_token":"sp_refresh_1"}"#
            } else if path == "/v1/me" {
                payload = #"{"id":"u1","display_name":"DonutFan","images":[{"url":"https://i.scdn.co/avatar.jpg"}]}"#
            } else if path == "/v1/me/playlists" {
                payload = #"{"items":[{"id":"pl1","name":"Night Drive","description":"Synth","images":[{"url":"https://i.scdn.co/pl.jpg"}]}]}"#
            } else if path == "/v1/search" {
                payload = #"{"tracks":{"items":[{"id":"t1","name":"Starlight","artists":[{"name":"Muse"}],"album":{"name":"Black Holes","images":[{"url":"https://i.scdn.co/cov.jpg"}]},"duration_ms":240000,"preview_url":"https://p.scdn.co/preview.mp3","external_ids":{"isrc":"GB123"}}]}}"#
            } else {
                payload = #"{}"#
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload.data(using: .utf8)!)
        }

        let provider = SpotifyProvider(keychain: keychain, session: makeSession())
        try await provider.exchangeCode("auth-code", codeVerifier: "verifier-123")
        #expect(try keychain.get(.spotifyAccessToken) == "sp_access_1")
        #expect(try keychain.get(.spotifyRefreshToken) == "sp_refresh_1")

        let profile = try #require(try await provider.fetchAccountProfile())
        #expect(profile.nickname == "DonutFan")

        let playlists = try await provider.fetchPlaylists()
        #expect(playlists.first?.name == "Night Drive")

        let tracks = try await provider.searchTracks(query: "Starlight", limit: 10)
        #expect(tracks.first?.externalTrackID == "t1")
        #expect(tracks.first?.isrc == "GB123")
        let preview = try await provider.resolvePlayableStreamURL(externalTrackID: "t1", quality: .standard)
        #expect(preview?.absoluteString == "https://p.scdn.co/preview.mp3")
    }

    @Test func searchTracksRespectsSpotifyLimit10AndPaginatesWhenRequestedOver10() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .spotifyClientID: "test-client-id",
            .spotifyAccessToken: "user-token"
        ])
        final class Counter: @unchecked Sendable {
            var limits: [String] = []
            var offsets: [String] = []
        }
        let counter = Counter()

        MockURLProtocol.handler = { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            let lim = components.queryItems?.first(where: { $0.name == "limit" })?.value ?? ""
            let off = components.queryItems?.first(where: { $0.name == "offset" })?.value ?? "0"
            counter.limits.append(lim)
            counter.offsets.append(off)
            #expect((Int(lim) ?? 99) <= 10)

            let startIdx = Int(off) ?? 0
            let itemsJSON = (0..<10).map { i in
                let id = "t\(startIdx + i)"
                return #"{"id":"\#(id)","name":"Track \#(id)","artists":[{"name":"SLANDER"}],"duration_ms":256000}"#
            }.joined(separator: ",")
            let payload = #"{"tracks":{"items":[\#(itemsJSON)]}}"#
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload.data(using: .utf8)!)
        }

        let provider = SpotifyProvider(keychain: keychain, session: makeSession())
        let tracks = try await provider.searchTracks(query: "love is gone", limit: 20)
        #expect(tracks.count == 20)
        #expect(counter.limits == ["10", "10"])
        #expect(counter.offsets == ["0", "10"])
    }

    @Test func ignoresAppRemoteFragmentCallbackInPKCEHandlerAndExecutesSpotifyConnectPlay() async throws {
        let keychain = InMemoryKeychainStore(initialValues: [
            .spotifyClientID: "test-client-id",
            .spotifyRedirectURI: "primedonut://spotify-callback",
            .spotifyAccessToken: "user-connect-token"
        ])

        final class Capture: @unchecked Sendable {
            var putBody: String?
            var putPath: String?
        }
        let capture = Capture()

        MockURLProtocol.handler = { request in
            let url = request.url!
            if request.httpMethod == "PUT" && url.path == "/v1/me/player/play" {
                capture.putPath = url.path
                if let body = request.httpBody {
                    capture.putBody = String(data: body, encoding: .utf8)
                } else if let stream = request.httpBodyStream {
                    stream.open()
                    defer { stream.close() }
                    var collected = Data()
                    var buffer = [UInt8](repeating: 0, count: 1024)
                    while stream.hasBytesAvailable {
                        let readCount = stream.read(&buffer, maxLength: buffer.count)
                        if readCount <= 0 { break }
                        collected.append(buffer, count: readCount)
                    }
                    capture.putBody = String(data: collected, encoding: .utf8)
                }
                let resp = HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{}".utf8))
        }

        let provider = SpotifyProvider(keychain: keychain, session: makeSession())
        let callbackURL = URL(string: "primedonut://spotify-callback#access_token=app_remote_tok_123&token_type=Bearer&expires_in=3600")!

        let pkceHandled = try await provider.handleRedirectCallbackURL(callbackURL)
        #expect(pkceHandled == false)

        let fragmentParams = SpotifyPlaybackEngine.parseFragmentParameters(from: callbackURL)
        #expect(fragmentParams["access_token"] == "app_remote_tok_123")

        let started = await provider.startConnectPlayback(trackID: "7tFiyTwD0nx5a1eklYtX2J", positionMs: 1200)
        #expect(started == true)
        #expect(capture.putPath == "/v1/me/player/play")
        #expect(capture.putBody?.contains("spotify:track:7tFiyTwD0nx5a1eklYtX2J") == true)
    }
}
