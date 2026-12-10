import Foundation
import Observation
import SwiftData
import SwiftUI
import MusicKit

@Observable
@MainActor
public final class AppDependencies {
    public let modelContainer: ModelContainer
    public let libraryActor: LibraryActor
    public let keychain: KeychainStore
    public let configStore: ConfigStore
    public let l10n: LocalizationManager
    public let localProvider: LocalAudioProvider
    public let appleMusicProvider: AppleMusicProvider
    public let neteaseProvider: NetEaseProvider
    public let spotifyProvider: SpotifyProvider
    public let youtubeMusicProvider: YouTubeMusicProvider
    public let matcher: CrossPlatformMatcher
    public let lyricsService: LyricsAggregatorService
    public let coordinator: UnifiedPlaybackCoordinator
    public let spotifyPlaybackEngine: SpotifyPlaybackEngine
    #if os(iOS)
    public let youtubeWebEngine: YouTubeWebPlayerEngine
    #endif
    public let fontManager: CustomFontManager
    public let wallpaperService: WallpaperStorageService

    public var currentCoverPalette: CoverPalette = .fallback
    public var allWallpapers: [WallpaperSnapshot] = []
    public var connectedProfiles: [MusicPlatform: PlatformAccountProfile] = [:]
    public var appleMusicAuthorized: Bool = MusicAuthorization.currentStatus == .authorized
    public var toastMessage: String?

    private var toastDismissTask: Task<Void, Never>?

    public init() {
        let container: ModelContainer
        do {
            container = try PersistenceContainer.makeContainer(inMemoryOnly: false)
        } catch {
            container = try! PersistenceContainer.makeContainer(inMemoryOnly: true)
        }
        self.modelContainer = container
        self.libraryActor = LibraryActor(modelContainer: container)
        self.keychain = KeychainStore()
        SecretsBootstrap.importLocalPlistIfNeeded(from: .main, into: keychain)
        SecretsBootstrap.syncBundledPlistChangesIfNeeded(from: .main, into: keychain)

        // Diego asked to remove the in-app Spotify connection
        // (2026-12-09): one-time wipe of the user-session tokens so
        // Spotify shows as disconnected and playback no longer hands off
        // to the Spotify app. The client ID/secret config keys are kept,
        // so reconnecting later only takes a fresh login.
        let spotifyDisconnectKey = "PrimeDonut.SpotifyDisconnectedV1"
        if !UserDefaults.standard.bool(forKey: spotifyDisconnectKey) {
            UserDefaults.standard.set(true, forKey: spotifyDisconnectKey)
            try? keychain.delete(.spotifyAccessToken)
            try? keychain.delete(.spotifyRefreshToken)
            try? keychain.delete(.spotifyAppRemoteToken)
            try? keychain.delete(.spotifyPKCEVerifier)
            try? keychain.delete(.spotifyPKCEState)
        }

        let config = ConfigStore()
        if !UserDefaults.standard.bool(forKey: "PrimeDonut.DidSetInAppPlaybackDefaultV2") {
            UserDefaults.standard.set(true, forKey: "PrimeDonut.DidSetInAppPlaybackDefaultV2")
            // Spotify is now a catalog source only: playback happens in-app via
            // YouTube Music -> Apple Music -> NetEase. Retire the old
            // "Spotify primary engine" default (DidSetSpotifyPrimaryDefaultV1).
            if config.preferredPrimaryPlatform == .spotify {
                config.preferPrimaryEngine = false
                config.preferredPrimaryPlatform = .youtubeMusic
            }
        }
        if !UserDefaults.standard.bool(forKey: "PrimeDonut.DidSetSpotifyPrimaryV3") {
            UserDefaults.standard.set(true, forKey: "PrimeDonut.DidSetSpotifyPrimaryV3")
            // Playback policy (user decision 2026-12-09, supersedes V2):
            // Spotify is the primary engine again via App Remote (full
            // tracks through the Spotify app), Apple Music is the secondary
            // source, NetEase third, and YouTube Music is removed from
            // playback.
            config.preferPrimaryEngine = true
            config.preferredPrimaryPlatform = .spotify
        }
        if !UserDefaults.standard.bool(forKey: "PrimeDonut.DidSetYouTubeMusicPrimaryV4") {
            UserDefaults.standard.set(true, forKey: "PrimeDonut.DidSetYouTubeMusicPrimaryV4")
            // Playback policy (user decision 2026-12-10, supersedes V3):
            // priority is YouTube Music -> Spotify -> Apple Music ->
            // NetEase (the recommendation tabs follow the same order),
            // so the preferred primary engine is YouTube Music (the
            // site player). Spotify stays connected via App Remote as
            // the second source.
            config.preferPrimaryEngine = true
            config.preferredPrimaryPlatform = .youtubeMusic
        }
        let localization = LocalizationManager()
        localization.selectedLanguage = config.language
        self.configStore = config
        self.l10n = localization

        let local = LocalAudioProvider(bundle: AppBundle.resources)
        let apple = AppleMusicProvider()
        let netease = NetEaseProvider(keychain: keychain, allowDirectWebFallback: true)
        let spotify = SpotifyProvider(keychain: keychain)
        let youtube = YouTubeMusicProvider(keychain: keychain)
        self.localProvider = local
        self.appleMusicProvider = apple
        self.neteaseProvider = netease
        self.spotifyProvider = spotify
        self.youtubeMusicProvider = youtube

        let matcher = CrossPlatformMatcher()
        let lyrics = LyricsAggregatorService()
        self.matcher = matcher
        self.lyricsService = lyrics

        let localEngine = AVPlayerEngine(platform: .local)
        let neteaseEngine = AVPlayerEngine(platform: .netease)
        let spotifyEngine = SpotifyPlaybackEngine(keychain: keychain, provider: spotify)
        // Spotify is the primary playback engine again (user decision
        // 2026-12-09): full tracks play via App Remote / Connect through
        // the Spotify app, so the preview-only restriction is off.
        spotifyEngine.inAppPreviewOnly = false
        self.spotifyPlaybackEngine = spotifyEngine
        #if os(iOS)
        let youtubeWebEngine = YouTubeWebPlayerEngine()
        self.youtubeWebEngine = youtubeWebEngine
        // EXPERIMENT (2026-12-09): YouTube Music plays through the real
        // music.youtube.com web app in a full-size WKWebView with a desktop
        // Safari UA and the stored YouTube cookies injected
        // (YouTubeSitePlayerEngine), replacing the composite direct-stream /
        // IFrame-embed engine. The embed web engine above is kept only as
        // PlayerView's video surface.
        let keychainStore = keychain
        // Temporary (2026-12-09): one-shot Spotify web-player probe.
        SpotifyWebProbe.shared.runOnce()
        let youtubeEngine = YouTubeSitePlayerEngine(cookieProvider: { (try? keychainStore.get(.youtubeCookie)) ?? nil })
        #else
        let youtubeEngine = AVPlayerEngine(platform: .youtubeMusic)
        #endif
        let appleEngine = MusicKitEngine()

        let audioSession = AudioSessionController()
        let sleepTimer = SleepTimerService()

        var coordinatorRef: UnifiedPlaybackCoordinator?
        let nowPlaying = NowPlayingController(
            onPlay: { await coordinatorRef?.togglePlayPause() },
            onPause: { await coordinatorRef?.togglePlayPause() },
            onNext: { await coordinatorRef?.nextTrack() },
            onPrevious: { await coordinatorRef?.previousTrack() },
            onSeek: { time in await coordinatorRef?.seek(to: time) }
        )

        let coordinator = UnifiedPlaybackCoordinator(
            engines: [
                .local: localEngine,
                .netease: neteaseEngine,
                .spotify: spotifyEngine,
                .youtubeMusic: youtubeEngine,
                .appleMusic: appleEngine
            ],
            providers: [
                .local: local,
                .netease: netease,
                .spotify: spotify,
                .youtubeMusic: youtube,
                .appleMusic: apple
            ],
            matcher: matcher,
            lyricsService: lyrics,
            libraryActor: libraryActor,
            configStore: config,
            audioSession: audioSession,
            nowPlaying: nowPlaying,
            sleepTimer: sleepTimer
        )
        coordinator.noStreamFailureMessageProvider = { [weak localization] in
            localization?.localized("player.error.noStreamAutoNext")
                ?? "Playback failed: platform returned no playable URL, advancing in 10s"
        }
        coordinator.lastResortStreamResolver = { track in
            await ITunesPreviewFallbackResolver.resolvePreviewURL(for: track)
        }
        coordinatorRef = coordinator
        self.coordinator = coordinator
        self.fontManager = CustomFontManager()
        self.wallpaperService = WallpaperStorageService(modelContainer: container)
    }

    public func bootstrapInitialContent() async {
        let demoTracks = await localProvider.loadDemoTracks()
        if !demoTracks.isEmpty {
            let demoPlaylist = await localProvider.loadDemoPlaylistDTO()
            _ = try? await libraryActor.syncMirrorPlaylist(demoPlaylist, tracks: demoTracks)
        }
        await refreshActiveWallpaper()
        await refreshAuthStates()
    }

    public func isPlatformLoggedIn(_ platform: MusicPlatform) -> Bool {
        switch platform {
        case .local:
            return true
        case .appleMusic:
            return appleMusicAuthorized
        case .netease:
            return connectedProfiles[.netease] != nil || keychain.hasValue(.neteaseCookie)
        case .spotify:
            return connectedProfiles[.spotify] != nil || keychain.hasValue(.spotifyAccessToken) || keychain.hasValue(.spotifyRefreshToken)
        case .youtubeMusic:
            return connectedProfiles[.youtubeMusic] != nil || keychain.hasValue(.youtubeCookie) || keychain.hasValue(.youtubeAccessToken)
        }
    }

    public func refreshAuthStates() async {
        appleMusicAuthorized = MusicAuthorization.currentStatus == .authorized

        var profiles: [MusicPlatform: PlatformAccountProfile] = [:]

        if keychain.hasValue(.neteaseCookie) {
            if let remote = try? await neteaseProvider.fetchAccountProfile() {
                profiles[.netease] = remote
            } else {
                profiles[.netease] = PlatformAccountProfile(platform: .netease, userID: "netease", nickname: l10n.localized("platform.netease"))
            }
        }

        if keychain.hasValue(.spotifyAccessToken) || keychain.hasValue(.spotifyRefreshToken) {
            if let remote = try? await spotifyProvider.fetchAccountProfile() {
                profiles[.spotify] = remote
            } else {
                profiles[.spotify] = PlatformAccountProfile(platform: .spotify, userID: "spotify", nickname: l10n.localized("platform.spotify"))
            }
        }

        if keychain.hasValue(.youtubeCookie) || keychain.hasValue(.youtubeAccessToken) {
            if let remote = try? await youtubeMusicProvider.fetchAccountProfile() {
                profiles[.youtubeMusic] = remote
            } else {
                profiles[.youtubeMusic] = PlatformAccountProfile(platform: .youtubeMusic, userID: "ytmusic", nickname: l10n.localized("platform.youtubeMusic"))
            }
        }

        connectedProfiles = profiles
    }

    public func signOut(platform: MusicPlatform) async {
        switch platform {
        case .netease:
            await neteaseProvider.signOut()
        case .spotify:
            await spotifyProvider.signOut()
        case .youtubeMusic:
            await youtubeMusicProvider.signOut()
        case .appleMusic, .local:
            break
        }
        await refreshAuthStates()
    }

    public func syncAllLoggedInPlaylists() async {
        var syncedCount = 0
        for provider in allProviders() where provider.platform != .local {
            let platform = provider.platform
            guard isPlatformLoggedIn(platform) else { continue }
            guard let playlists = try? await provider.fetchPlaylists() else { continue }
            for playlist in playlists.prefix(20) {
                if let tracks = try? await provider.fetchPlaylistTracks(externalPlaylistID: playlist.externalPlaylistID) {
                    _ = try? await libraryActor.syncMirrorPlaylist(playlist, tracks: tracks)
                    syncedCount += 1
                }
            }
        }
        if syncedCount > 0 {
            showToast("\(l10n.localized("library.syncSuccess")) (\(syncedCount))")
        } else {
            showToast(l10n.localized("library.syncNoneConnected"))
        }
    }

    public func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    public func handleIncomingURL(_ url: URL) async {
        if await spotifyPlaybackEngine.handleOpenURL(url) {
            await refreshAuthStates()
            return
        }
        do {
            let handled = try await spotifyProvider.handleRedirectCallbackURL(url)
            if handled {
                await refreshAuthStates()
                showToast(l10n.localized("auth.loginSuccess"))
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    public func setLanguage(_ language: AppLanguage) {
        configStore.language = language
        l10n.selectedLanguage = language
    }

    public func refreshActiveWallpaper() async {
        allWallpapers = (try? await wallpaperService.fetchAllWallpapers()) ?? []
    }

    public func resolvedWallpaperURL(isDarkMode: Bool) -> URL? {
        WallpaperStorageService.resolveActiveURL(from: allWallpapers, isDarkMode: isDarkMode)
    }

    public func allProviders() -> [MusicPlatformProvider] {
        [localProvider, appleMusicProvider, neteaseProvider, spotifyProvider, youtubeMusicProvider]
    }
}
