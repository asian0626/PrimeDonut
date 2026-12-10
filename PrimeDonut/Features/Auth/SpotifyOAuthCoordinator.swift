import Foundation
#if os(iOS)
import AuthenticationServices
import UIKit

@MainActor
final class SpotifyOAuthCoordinator: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var activeSession: ASWebAuthenticationSession?

    /// Jumps directly into the installed Spotify iOS app (`spotify-action://authorize`).
    /// Returns `true` if handed off to Spotify app (callback arrives via `.onOpenURL`),
    /// or `false` if Spotify app is not installed and it fell back to `ASWebAuthenticationSession`.
    @discardableResult
    func authorizeViaSpotifyApp(using provider: SpotifyProvider) async throws -> Bool {
        let authRequest = try await provider.makeAuthorizationSession()
        let canOpenSpotify = UIApplication.shared.canOpenURL(URL(string: "spotify-action://")!)
            || UIApplication.shared.canOpenURL(URL(string: "spotify:")!)

        if canOpenSpotify {
            let opened = await UIApplication.shared.open(authRequest.appURL)
            if opened {
                return true
            }
        }

        try await runWebAuthSession(authRequest: authRequest, provider: provider)
        return false
    }

    func authorizeViaWeb(using provider: SpotifyProvider) async throws {
        let authRequest = try await provider.makeAuthorizationSession()
        try await runWebAuthSession(authRequest: authRequest, provider: provider)
    }

    private func runWebAuthSession(
        authRequest: SpotifyAuthorizationRequest,
        provider: SpotifyProvider
    ) async throws {
        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authRequest.url,
                callbackURLScheme: "primedonut"
            ) { url, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: URLError(.cancelled))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            if !session.start() {
                self.activeSession = nil
                continuation.resume(throwing: URLError(.cannotLoadFromNetwork))
            }
        }
        activeSession = nil
        _ = try await provider.handleRedirectCallbackURL(callbackURL)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let windowScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return windowScene?.keyWindow ?? UIWindow()
    }
}
#endif
