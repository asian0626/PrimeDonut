import Foundation
import AVFoundation

public final class AVPlayerEngine: PlaybackEngine, @unchecked Sendable {
    public let platform: MusicPlatform
    public let capabilities: EngineCapabilities = [
        .playPauseSeek,
        .variableSpeed,
        .backgroundAudio,
        .waveformEnvelope,
        .offlineDownload
    ]
    public var requiresDirectStreamURL: Bool { true }
    public let events: AsyncStream<EngineEvent>
    /// Extra HTTP headers sent with every media request (e.g. the client
    /// User-Agent a stream URL was issued for). Empty means default headers.
    public var httpHeaderFields: [String: String] = [:]
    private let continuation: AsyncStream<EngineEvent>.Continuation

    /// Recursively renders an NSError chain (underlying errors, failing URL)
    /// for the temporary YouTube diagnostics.
    private static func describeError(_ error: NSError?, depth: Int = 0) -> String {
        guard let error, depth < 4 else { return "<none>" }
        var parts = ["domain=\(error.domain) code=\(error.code) desc=\(error.localizedDescription)"]
        if let failingURL = error.userInfo[NSURLErrorFailingURLStringErrorKey] as? String {
            parts.append("failingURL=\(failingURL)")
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("underlying[\(describeError(underlying, depth: depth + 1))]")
        }
        let extraKeys = error.userInfo.keys.filter {
            $0 != NSUnderlyingErrorKey && $0 != NSURLErrorFailingURLStringErrorKey && !$0.hasPrefix("NSLocalized")
        }
        if !extraKeys.isEmpty {
            parts.append("userInfoKeys=\(extraKeys.sorted().joined(separator: ","))")
        }
        return parts.joined(separator: " ")
    }

    private func makePlayerItem(url: URL) -> AVPlayerItem {
        guard !httpHeaderFields.isEmpty else {
            return AVPlayerItem(url: url)
        }
        var options: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": httpHeaderFields]
        // AVFoundation has a dedicated user-agent option (value: the UA
        // string as UTF-8 data). The header-fields route alone was not
        // honored for media requests — googlevideo answered the asset
        // loader with HTTP 403 while the same URL fetched fine via
        // URLSession carrying this UA (diagnosed 2026-12-09) — so set the
        // UA through the dedicated key as well.
        if let userAgent = httpHeaderFields["User-Agent"] {
            options["AVURLAssetHTTPUserAgentKey"] = Data(userAgent.utf8)
        }
        let asset = AVURLAsset(url: url, options: options)
        return AVPlayerItem(asset: asset)
    }

    private let player = AVQueuePlayer()
    private let lock = NSLock()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var currentRate: Float = 1.0
    private var itemExternalIDs: [ObjectIdentifier: String] = [:]

    public init(platform: MusicPlatform) {
        self.platform = platform
        var captured: AsyncStream<EngineEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
        installObservers()
    }

    deinit {
        statusObserver?.invalidate()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let failObserver {
            NotificationCenter.default.removeObserver(failObserver)
        }
        continuation.finish()
    }

    private final class ReadinessGate: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Error>?
        private var resolvedResult: Result<Void, Error>?
        private var observation: NSKeyValueObservation?
        private var timeoutTask: Task<Void, Never>?

        func install(
            continuation: CheckedContinuation<Void, Error>,
            observation: NSKeyValueObservation,
            timeoutTask: Task<Void, Never>
        ) {
            let early: Result<Void, Error>? = lock.withLock {
                if let resolvedResult {
                    return resolvedResult
                }
                self.continuation = continuation
                self.observation = observation
                self.timeoutTask = timeoutTask
                return nil
            }
            if let early {
                observation.invalidate()
                timeoutTask.cancel()
                continuation.resume(with: early)
            }
        }

        func finish(_ result: Result<Void, Error>) {
            let pair: (CheckedContinuation<Void, Error>?, NSKeyValueObservation?, Task<Void, Never>?) = lock.withLock {
                guard resolvedResult == nil else { return (nil, nil, nil) }
                resolvedResult = result
                let cont = continuation
                let obs = observation
                let task = timeoutTask
                continuation = nil
                observation = nil
                timeoutTask = nil
                return (cont, obs, task)
            }
            pair.1?.invalidate()
            pair.2?.cancel()
            if let cont = pair.0 {
                cont.resume(with: result)
            }
        }
    }

    public func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
        guard let urlStr = binding.streamURLString, let url = URL(string: urlStr) else {
            continuation.yield(.stateChanged(.failed("Missing playable stream URL"), isPlaying: false))
            throw PlaybackCoordinatorError.missingStreamURL
        }

        try Task.checkCancellation()
        continuation.yield(.stateChanged(.loading, isPlaying: false))

        let rate = lock.withLock { currentRate }
        let item = makePlayerItem(url: url)
        lock.withLock {
            itemExternalIDs.removeAll()
            itemExternalIDs[ObjectIdentifier(item)] = binding.externalTrackID
        }

        await MainActor.run {
            statusObserver?.invalidate()
            statusObserver = nil
            player.pause()
            player.removeAllItems()
            player.insert(item, after: nil)
        }

        let gate = ReadinessGate()
        let platformValue = platform
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    Task { @MainActor in
                        if Task.isCancelled {
                            gate.finish(.failure(CancellationError()))
                            return
                        }
                        let obs = item.observe(\.status, options: [.initial, .new]) { observedItem, _ in
                            switch observedItem.status {
                            case .readyToPlay:
                                gate.finish(.success(()))
                            case .failed:
                                gate.finish(.failure(PlaybackCoordinatorError.trackUnavailable(platformValue)))
                            case .unknown:
                                break
                            @unknown default:
                                break
                            }
                        }
                        let timeout = Task {
                            try? await Task.sleep(for: .seconds(10))
                            guard !Task.isCancelled else { return }
                            gate.finish(.failure(PlaybackCoordinatorError.trackUnavailable(platformValue)))
                        }
                        gate.install(continuation: cont, observation: obs, timeoutTask: timeout)
                        // Re-check status synchronously in case KVO settled before install ran
                        switch item.status {
                        case .readyToPlay:
                            gate.finish(.success(()))
                        case .failed:
                            gate.finish(.failure(PlaybackCoordinatorError.trackUnavailable(platformValue)))
                        case .unknown:
                            break
                        @unknown default:
                            break
                        }
                    }
                }
            } onCancel: {
                gate.finish(.failure(CancellationError()))
            }
        } catch is CancellationError {
            lock.withLock {
                _ = itemExternalIDs.removeValue(forKey: ObjectIdentifier(item))
            }
            await MainActor.run {
                if player.currentItem === item {
                    player.pause()
                    player.removeAllItems()
                }
            }
            throw CancellationError()
        } catch {
            if let nsError = item.error as NSError? {
                ytDiag("YTDiag avplayer: item failed during load \(Self.describeError(nsError))")
            } else {
                ytDiag("YTDiag avplayer: load failed without item error: \(error.localizedDescription)")
            }
            let message = item.error?.localizedDescription ?? error.localizedDescription
            lock.withLock {
                itemExternalIDs.removeAll()
            }
            await MainActor.run {
                statusObserver?.invalidate()
                statusObserver = nil
                player.pause()
                player.removeAllItems()
            }
            continuation.yield(.stateChanged(.failed(message), isPlaying: false))
            throw PlaybackCoordinatorError.trackUnavailable(platform)
        }

        try Task.checkCancellation()

        await MainActor.run {
            let extID = binding.externalTrackID
            statusObserver?.invalidate()
            statusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                guard let self, observedItem.status == .failed else { return }
                let stillOwned = self.lock.withLock {
                    self.itemExternalIDs[ObjectIdentifier(observedItem)] == extID
                }
                guard stillOwned else { return }
                if let nsError = observedItem.error as NSError? {
                    ytDiag("YTDiag avplayer: item failed after load \(Self.describeError(nsError))")
                }
                let errMsg = observedItem.error?.localizedDescription ?? "Playback failed."
                self.continuation.yield(.stateChanged(.failed(errMsg), isPlaying: false))
            }

            if startAt > 0 {
                let cmTime = CMTime(seconds: startAt, preferredTimescale: 600)
                player.seek(to: cmTime)
            }
            player.playImmediately(atRate: rate)
        }
        continuation.yield(.stateChanged(.ready, isPlaying: true))
    }

    public func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
        let pairs: [(AVPlayerItem, String)] = bindings.compactMap { binding in
            guard let urlStr = binding.streamURLString, let url = URL(string: urlStr) else { return nil }
            return (makePlayerItem(url: url), binding.externalTrackID)
        }
        guard !pairs.isEmpty else { return }
        lock.withLock {
            for (item, extID) in pairs {
                itemExternalIDs[ObjectIdentifier(item)] = extID
            }
        }
        await MainActor.run {
            for (item, _) in pairs {
                if player.canInsert(item, after: nil) {
                    player.insert(item, after: nil)
                }
            }
        }
    }

    public func pause() async {
        await MainActor.run { player.pause() }
        continuation.yield(.stateChanged(.ready, isPlaying: false))
    }

    public func resume() async {
        let rate = lock.withLock { currentRate }
        await MainActor.run { player.playImmediately(atRate: rate) }
        continuation.yield(.stateChanged(.ready, isPlaying: true))
    }

    public func stop() async {
        lock.withLock { itemExternalIDs.removeAll() }
        await MainActor.run {
            statusObserver?.invalidate()
            statusObserver = nil
            player.pause()
            player.removeAllItems()
        }
        continuation.yield(.stateChanged(.idle, isPlaying: false))
    }

    public func seek(to time: TimeInterval) async {
        let target = CMTime(seconds: max(0, time), preferredTimescale: 600)
        await MainActor.run {
            player.seek(to: target)
        }
    }

    public func setPlaybackRate(_ rate: Float) async {
        let clamped = min(max(rate, 0.5), 2.0)
        lock.withLock { currentRate = clamped }
        await MainActor.run {
            if player.timeControlStatus == .playing {
                player.rate = clamped
            }
        }
    }

    private func installObservers() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            let durationSeconds = self.player.currentItem?.duration.seconds ?? 0
            let safeDuration = durationSeconds.isFinite && durationSeconds > 0 ? durationSeconds : 0
            let current = time.seconds.isFinite ? max(0, time.seconds) : 0
            self.continuation.yield(.progress(currentTime: current, duration: safeDuration))
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, let finishedItem = notification.object as? AVPlayerItem else { return }
            let finishedID = ObjectIdentifier(finishedItem)
            let isOwned = self.lock.withLock {
                self.itemExternalIDs.removeValue(forKey: finishedID) != nil
            }
            guard isOwned else { return }

            if let nextItem = self.player.currentItem, nextItem !== finishedItem {
                let nextExtID = self.lock.withLock { self.itemExternalIDs[ObjectIdentifier(nextItem)] }
                self.continuation.yield(.didAdvanceToQueuedItem(externalTrackID: nextExtID))
            } else {
                self.continuation.yield(.didFinishTrack)
            }
        }

        _ = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.playbackStalledNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let stalledItem = notification.object as? AVPlayerItem else { return }
            let errText = (stalledItem.error as NSError?).map { "\($0.domain) \($0.code)" } ?? "-"
            ytDiag("YTDiag avplayer: playback stalled, itemError=\(errText)")
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, let failedItem = notification.object as? AVPlayerItem else { return }
            let isOwned = self.lock.withLock {
                self.itemExternalIDs[ObjectIdentifier(failedItem)] != nil
            }
            guard isOwned else { return }
            let message = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                ?? "Playback failed."
            self.continuation.yield(.stateChanged(.failed(message), isPlaying: false))
        }
    }
}
