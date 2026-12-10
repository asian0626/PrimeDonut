import Foundation
import AVFoundation

#if canImport(SpotifyiOS) && os(iOS)
@preconcurrency import SpotifyiOS
import UIKit
#endif

public final class SpotifyPlaybackEngine: PlaybackEngine, @unchecked Sendable {
    private enum ActiveTransport {
        case none
        case appRemote
        case webConnect
        case previewAV
    }

    public let platform: MusicPlatform = .spotify
    public let capabilities: EngineCapabilities = [.playPauseSeek, .backgroundAudio]
    public var requiresDirectStreamURL: Bool { false }

    /// When true, playback never leaves PrimeDonut: App Remote and Spotify Connect
    /// are skipped and only the in-app AVPlayer preview stream is used.
    public var inAppPreviewOnly = false
    public let events: AsyncStream<EngineEvent>

    private let continuation: AsyncStream<EngineEvent>.Continuation
    private let keychain: KeychainStoring
    private let provider: SpotifyProvider
    private let stateLock = NSLock()
    private var activeTransport: ActiveTransport = .none
    private var webConnectPollTask: Task<Void, Never>?
    private var activeTrackID: String?
    private var maxConnectProgress: TimeInterval = 0

    private lazy var previewEngine: AVPlayerEngine = {
        let engine = AVPlayerEngine(platform: .spotify)
        Task { [weak self] in
            for await event in engine.events {
                guard let self else { return }
                let isPreview = self.stateLock.withLock { self.activeTransport == .previewAV }
                if isPreview {
                    self.continuation.yield(event)
                }
            }
        }
        return engine
    }()

    #if canImport(SpotifyiOS) && os(iOS)
    private var remoteCoordinator: AppRemoteCoordinator?
    #endif

    public init(keychain: KeychainStoring, provider: SpotifyProvider) {
        self.keychain = keychain
        self.provider = provider
        var captured: AsyncStream<EngineEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
    }

    deinit {
        webConnectPollTask?.cancel()
        continuation.finish()
    }

    // MARK: - Helpers

    internal static func cleanTrackID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("spotify:track:") {
            return String(trimmed.dropFirst("spotify:track:".count))
        }
        return trimmed
    }

    internal static func parseFragmentParameters(from url: URL) -> [String: String] {
        guard let fragment = url.fragment, !fragment.isEmpty else {
            return [:]
        }
        var dummy = URLComponents()
        dummy.percentEncodedQuery = fragment
        var result: [String: String] = [:]
        for item in dummy.queryItems ?? [] {
            if let value = item.value {
                result[item.name] = value
            }
        }
        return result
    }

    @MainActor
    public func handleOpenURL(_ url: URL) async -> Bool {
        #if canImport(SpotifyiOS) && os(iOS)
        let coordinator = getOrCreateRemoteCoordinator()
        return coordinator.handleOpenURL(url)
        #else
        return false
        #endif
    }

    // MARK: - PlaybackEngine

    public func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
        try Task.checkCancellation()
        continuation.yield(.stateChanged(.loading, isPlaying: false))
        stopWebConnectPolling()

        let trackID = Self.cleanTrackID(binding.externalTrackID)
        guard !trackID.isEmpty else {
            throw PlaybackCoordinatorError.trackUnavailable(.spotify)
        }

        #if canImport(SpotifyiOS) && os(iOS)
        if !inAppPreviewOnly {
        let coordinator = await getOrCreateRemoteCoordinator()
        do {
            try await coordinator.play(trackID: trackID, startAt: max(0, startAt))
            stateLock.withLock {
                activeTransport = .appRemote
                activeTrackID = trackID
            }
            return
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Fall through to Connect Web API / preview stream below.
        }
        }
        #endif

        if !inAppPreviewOnly, await provider.startConnectPlayback(trackID: trackID, positionMs: Int(max(0, startAt) * 1000)) {
            stateLock.withLock {
                activeTransport = .webConnect
                activeTrackID = trackID
                maxConnectProgress = max(0, startAt)
            }
            continuation.yield(.stateChanged(.ready, isPlaying: true))
            startWebConnectPolling(trackID: trackID)
            return
        }

        if let previewURL = binding.streamURLString, !previewURL.isEmpty {
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            stateLock.withLock {
                activeTransport = .previewAV
                activeTrackID = trackID
            }
            try await previewEngine.loadAndPlay(binding: binding, startAt: startAt)
            return
        }

        continuation.yield(.stateChanged(.failed("Spotify playback unavailable"), isPlaying: false))
        throw PlaybackCoordinatorError.trackUnavailable(.spotify)
    }

    public func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
        // Spotify playback switches track-by-track cleanly via coordinator.
    }

    public func pause() async {
        let transport = stateLock.withLock { activeTransport }
        switch transport {
        case .appRemote:
            #if canImport(SpotifyiOS) && os(iOS)
            await getOrCreateRemoteCoordinator().pause()
            #endif
            continuation.yield(.stateChanged(.ready, isPlaying: false))
        case .webConnect:
            _ = await provider.pauseConnectPlayback()
            continuation.yield(.stateChanged(.ready, isPlaying: false))
        case .previewAV:
            await previewEngine.pause()
        case .none:
            break
        }
    }

    public func resume() async {
        let transport = stateLock.withLock { activeTransport }
        switch transport {
        case .appRemote:
            #if canImport(SpotifyiOS) && os(iOS)
            await getOrCreateRemoteCoordinator().resume()
            #endif
            continuation.yield(.stateChanged(.ready, isPlaying: true))
        case .webConnect:
            _ = await provider.resumeConnectPlayback()
            continuation.yield(.stateChanged(.ready, isPlaying: true))
        case .previewAV:
            await previewEngine.resume()
        case .none:
            break
        }
    }

    public func stop() async {
        stopWebConnectPolling()
        let transport = stateLock.withLock {
            let current = activeTransport
            activeTransport = .none
            activeTrackID = nil
            maxConnectProgress = 0
            return current
        }
        switch transport {
        case .appRemote:
            #if canImport(SpotifyiOS) && os(iOS)
            await getOrCreateRemoteCoordinator().stop()
            #endif
        case .webConnect:
            _ = await provider.pauseConnectPlayback()
        case .previewAV:
            await previewEngine.stop()
        case .none:
            break
        }
        continuation.yield(.stateChanged(.idle, isPlaying: false))
    }

    public func seek(to time: TimeInterval) async {
        let clamped = max(0, time)
        let transport = stateLock.withLock { activeTransport }
        switch transport {
        case .appRemote:
            #if canImport(SpotifyiOS) && os(iOS)
            await getOrCreateRemoteCoordinator().seek(to: clamped)
            #endif
        case .webConnect:
            _ = await provider.seekConnectPlayback(positionMs: Int(clamped * 1000))
        case .previewAV:
            await previewEngine.seek(to: clamped)
        case .none:
            break
        }
    }

    public func setPlaybackRate(_ rate: Float) async {
        let transport = stateLock.withLock { activeTransport }
        if transport == .previewAV {
            await previewEngine.setPlaybackRate(rate)
        }
    }

    // MARK: - Web Connect Polling

    private func startWebConnectPolling(trackID: String) {
        stopWebConnectPolling()
        webConnectPollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                let stillActive = self.stateLock.withLock {
                    self.activeTransport == .webConnect && self.activeTrackID == trackID
                }
                guard stillActive else { return }
                guard let snapshot = await self.provider.fetchConnectPlaybackState() else {
                    continue
                }
                guard !Task.isCancelled else { return }

                let currentID = snapshot.trackID
                if let currentID, currentID == trackID {
                    self.stateLock.withLock {
                        self.maxConnectProgress = max(self.maxConnectProgress, snapshot.progressSeconds)
                    }
                    self.continuation.yield(.progress(
                        currentTime: snapshot.progressSeconds,
                        duration: snapshot.durationSeconds
                    ))
                    self.continuation.yield(.stateChanged(.ready, isPlaying: snapshot.isPlaying))

                    let peak = self.stateLock.withLock { self.maxConnectProgress }
                    if snapshot.durationSeconds > 5,
                       peak >= max(5.0, snapshot.durationSeconds - 3.0),
                       !snapshot.isPlaying,
                       snapshot.progressSeconds < 1.0 {
                        self.stateLock.withLock { self.activeTrackID = nil }
                        self.continuation.yield(.didFinishTrack)
                        return
                    }
                } else if let currentID, !currentID.isEmpty {
                    let peak = self.stateLock.withLock { self.maxConnectProgress }
                    if peak >= 5.0 {
                        self.stateLock.withLock { self.activeTrackID = nil }
                        self.continuation.yield(.didFinishTrack)
                        return
                    }
                }
            }
        }
    }

    private func stopWebConnectPolling() {
        webConnectPollTask?.cancel()
        webConnectPollTask = nil
    }

    #if canImport(SpotifyiOS) && os(iOS)
    @MainActor
    private func getOrCreateRemoteCoordinator() -> AppRemoteCoordinator {
        if let existing = remoteCoordinator {
            return existing
        }
        let created = AppRemoteCoordinator(keychain: keychain, continuation: continuation)
        remoteCoordinator = created
        return created
    }
    #endif
}

// MARK: - iOS App Remote Coordinator

#if canImport(SpotifyiOS) && os(iOS)
private struct RemotePlayerStateSnapshot: Sendable {
    let trackURI: String
    let positionMs: Int
    let durationMs: UInt
    let isPaused: Bool
}

@MainActor
private final class AppRemoteCoordinator: NSObject, SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate {
    private let keychain: KeychainStoring
    private let continuation: AsyncStream<EngineEvent>.Continuation
    private var appRemote: SPTAppRemote?
    private var pollTask: Task<Void, Never>?

    private var currentTrackURI: String?
    private var maxObservedPositionSeconds: TimeInterval = 0
    private var isSessionActive = false
    private var pendingConnectContinuation: CheckedContinuation<Void, Error>?
    private var pendingTimeoutTask: Task<Void, Never>?

    init(keychain: KeychainStoring, continuation: AsyncStream<EngineEvent>.Continuation) {
        self.keychain = keychain
        self.continuation = continuation
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc nonisolated private func handleDidBecomeActive() {
        Task { @MainActor [weak self] in
            self?.reconnectIfNeededOnForeground()
        }
    }

    func handleOpenURL(_ url: URL) -> Bool {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if components?.queryItems?.contains(where: { $0.name == "code" }) == true {
            return false
        }

        let remote = ensureAppRemote()
        let params = remote?.authorizationParameters(from: url) ?? SpotifyPlaybackEngine.parseFragmentParameters(from: url)
        guard !params.isEmpty else {
            return false
        }

        if let token = params[SPTAppRemoteAccessTokenKey] ?? params["access_token"], !token.isEmpty {
            try? keychain.set(token, for: .spotifyAppRemoteToken)
            remote?.connectionParameters.accessToken = token
            if isSessionActive || pendingConnectContinuation != nil {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(150))
                    guard let self, let activeRemote = self.appRemote else { return }
                    if !activeRemote.isConnected {
                        activeRemote.connect()
                    }
                }
            }
            return true
        }

        if let err = params[SPTAppRemoteErrorDescriptionKey] ?? params[SPTAppRemoteErrorKey] ?? params["error"],
           !err.isEmpty {
            failPendingConnect(with: PlaybackCoordinatorError.trackUnavailable(.spotify))
            return true
        }

        return false
    }

    func play(trackID: String, startAt: TimeInterval) async throws {
        guard let remote = ensureAppRemote() else {
            throw PlaybackCoordinatorError.trackUnavailable(.spotify)
        }
        guard UIApplication.shared.canOpenURL(URL(string: "spotify:")!) else {
            throw PlaybackCoordinatorError.trackUnavailable(.spotify)
        }

        let uri = "spotify:track:\(trackID)"
        isSessionActive = true
        currentTrackURI = uri
        maxObservedPositionSeconds = max(0, startAt)

        if let appToken = (try? keychain.get(.spotifyAppRemoteToken)) ?? (try? keychain.get(.spotifyAccessToken)),
           !appToken.isEmpty {
            remote.connectionParameters.accessToken = appToken
        }

        if !remote.isConnected {
            if remote.connectionParameters.accessToken != nil {
                do {
                    try await connectWithTimeout(remote: remote, timeoutSeconds: 1.5)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Spotify app may be suspended in background; fall through to wake & authorize if needed.
                }
            }

            if !remote.isConnected {
                try await authorizeAndConnect(remote: remote, uri: uri)
            }
        }

        try Task.checkCancellation()
        try await playOnConnectedRemote(remote: remote, uri: uri, startAt: startAt)
    }

    func pause() {
        appRemote?.playerAPI?.pause(nil)
    }

    func resume() {
        guard let remote = ensureAppRemote() else { return }
        if remote.isConnected {
            remote.playerAPI?.resume(nil)
        } else if let uri = currentTrackURI {
            remote.authorizeAndPlayURI(
                uri,
                asRadio: false,
                additionalScopes: ["streaming", "user-read-playback-state", "user-modify-playback-state"],
                completionHandler: nil
            )
        }
    }

    func stop() {
        isSessionActive = false
        currentTrackURI = nil
        maxObservedPositionSeconds = 0
        pollTask?.cancel()
        pollTask = nil
        failPendingConnect(with: CancellationError())
        if let remote = appRemote, remote.isConnected {
            remote.playerAPI?.pause(nil)
            remote.disconnect()
        }
    }

    func seek(to seconds: TimeInterval) {
        let ms = Int(max(0, seconds) * 1000)
        appRemote?.playerAPI?.seek(toPosition: ms, callback: nil)
    }

    // MARK: - Private Connection & Polling

    private func ensureAppRemote() -> SPTAppRemote? {
        if let existing = appRemote {
            return existing
        }
        guard let clientID = try? keychain.get(.spotifyClientID),
              !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let redirectRaw = (try? keychain.get(.spotifyRedirectURI))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let redirectString = (redirectRaw?.isEmpty == false ? redirectRaw : nil) ?? "primedonut://spotify-callback"
        guard let redirectURL = URL(string: redirectString) else {
            return nil
        }

        let config = SPTConfiguration(clientID: clientID, redirectURL: redirectURL)
        let created = SPTAppRemote(configuration: config, logLevel: .none)
        created.delegate = self
        if let token = (try? keychain.get(.spotifyAppRemoteToken)) ?? (try? keychain.get(.spotifyAccessToken)),
           !token.isEmpty {
            created.connectionParameters.accessToken = token
        }
        appRemote = created
        return created
    }

    private func reconnectIfNeededOnForeground() {
        guard let remote = appRemote,
              !remote.isConnected,
              remote.connectionParameters.accessToken != nil,
              (pendingConnectContinuation != nil || isSessionActive) else {
            return
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, let activeRemote = self.appRemote, !activeRemote.isConnected else { return }
            activeRemote.connect()
        }
    }

    private func connectWithTimeout(remote: SPTAppRemote, timeoutSeconds: TimeInterval) async throws {
        failPendingConnect(with: CancellationError())
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                self.pendingConnectContinuation = cont
                self.pendingTimeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(timeoutSeconds))
                    guard let self, !Task.isCancelled else { return }
                    self.failPendingConnect(with: PlaybackCoordinatorError.trackUnavailable(.spotify))
                }
                remote.connect()
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.failPendingConnect(with: CancellationError())
            }
        }
    }

    private func authorizeAndConnect(remote: SPTAppRemote, uri: String) async throws {
        failPendingConnect(with: CancellationError())
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                self.pendingConnectContinuation = cont
                self.pendingTimeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(25))
                    guard let self, !Task.isCancelled else { return }
                    self.failPendingConnect(with: PlaybackCoordinatorError.trackUnavailable(.spotify))
                }
                remote.authorizeAndPlayURI(
                    uri,
                    asRadio: false,
                    additionalScopes: ["streaming", "user-read-playback-state", "user-modify-playback-state"]
                ) { [weak self] canOpen in
                    if !canOpen {
                        Task { @MainActor [weak self] in
                            self?.failPendingConnect(with: PlaybackCoordinatorError.trackUnavailable(.spotify))
                        }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.failPendingConnect(with: CancellationError())
            }
        }
    }

    private func playOnConnectedRemote(remote: SPTAppRemote, uri: String, startAt: TimeInterval) async throws {
        remote.playerAPI?.delegate = self
        remote.playerAPI?.subscribe { _, _ in }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            guard let playerAPI = remote.playerAPI else {
                cont.resume(throwing: PlaybackCoordinatorError.trackUnavailable(.spotify))
                return
            }
            playerAPI.play(uri) { _, error in
                if error != nil {
                    cont.resume(throwing: PlaybackCoordinatorError.trackUnavailable(.spotify))
                } else {
                    cont.resume(returning: ())
                }
            }
        }

        if startAt > 0.5 {
            remote.playerAPI?.seek(toPosition: Int(startAt * 1000), callback: nil)
        }

        continuation.yield(.stateChanged(.ready, isPlaying: true))
        startPolling(uri: uri)
    }

    private func startPolling(uri: String) {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled,
                      self.isSessionActive,
                      self.currentTrackURI == uri,
                      let remote = self.appRemote,
                      remote.isConnected else {
                    continue
                }
                remote.playerAPI?.getPlayerState { [weak self] result, _ in
                    guard let state = result as? SPTAppRemotePlayerState else { return }
                    let snapshot = RemotePlayerStateSnapshot(
                        trackURI: state.track.uri,
                        positionMs: state.playbackPosition,
                        durationMs: state.track.duration,
                        isPaused: state.isPaused
                    )
                    Task { @MainActor [weak self] in
                        self?.handlePlayerStateSnapshot(snapshot)
                    }
                }
            }
        }
    }

    private func handlePlayerStateSnapshot(_ snapshot: RemotePlayerStateSnapshot) {
        guard isSessionActive, let expectedURI = currentTrackURI else { return }

        let currentSeconds = Double(max(0, snapshot.positionMs)) / 1000.0
        let durationSeconds = Double(snapshot.durationMs) / 1000.0

        if snapshot.trackURI == expectedURI {
            maxObservedPositionSeconds = max(maxObservedPositionSeconds, currentSeconds)
            continuation.yield(.progress(currentTime: currentSeconds, duration: durationSeconds))
            continuation.yield(.stateChanged(.ready, isPlaying: !snapshot.isPaused))

            if durationSeconds > 5,
               maxObservedPositionSeconds >= max(5.0, durationSeconds - 3.0),
               snapshot.isPaused,
               snapshot.positionMs == 0 {
                currentTrackURI = nil
                continuation.yield(.didFinishTrack)
            }
        } else if maxObservedPositionSeconds >= 5.0 {
            currentTrackURI = nil
            continuation.yield(.didFinishTrack)
        }
    }

    private func succeedPendingConnect() {
        guard let cont = pendingConnectContinuation else { return }
        pendingConnectContinuation = nil
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = nil
        cont.resume(returning: ())
    }

    private func failPendingConnect(with error: Error) {
        guard let cont = pendingConnectContinuation else { return }
        pendingConnectContinuation = nil
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = nil
        cont.resume(throwing: error)
    }

    // MARK: - SPTAppRemoteDelegate & SPTAppRemotePlayerStateDelegate

    nonisolated func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            appRemote.playerAPI?.delegate = self
            appRemote.playerAPI?.subscribe { _, _ in }
            self.succeedPendingConnect()
        }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: (any Error)?) {
        Task { @MainActor [weak self] in
            self?.failPendingConnect(with: PlaybackCoordinatorError.trackUnavailable(.spotify))
        }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: (any Error)?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.failPendingConnect(with: PlaybackCoordinatorError.trackUnavailable(.spotify))
            if self.isSessionActive {
                self.continuation.yield(.stateChanged(.ready, isPlaying: false))
            }
        }
    }

    nonisolated func playerStateDidChange(_ playerState: any SPTAppRemotePlayerState) {
        let snapshot = RemotePlayerStateSnapshot(
            trackURI: playerState.track.uri,
            positionMs: playerState.playbackPosition,
            durationMs: playerState.track.duration,
            isPaused: playerState.isPaused
        )
        Task { @MainActor [weak self] in
            self?.handlePlayerStateSnapshot(snapshot)
        }
    }
}
#endif
