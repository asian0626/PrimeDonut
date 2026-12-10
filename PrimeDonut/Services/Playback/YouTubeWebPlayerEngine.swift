#if canImport(WebKit) && os(iOS)
import Foundation
import WebKit
import UIKit

public final class YouTubeWebPlayerEngine: PlaybackEngine, @unchecked Sendable {
    public let platform: MusicPlatform = .youtubeMusic
    public let capabilities: EngineCapabilities = [.playPauseSeek, .variableSpeed]
    public var requiresDirectStreamURL: Bool { false }
    public let events: AsyncStream<EngineEvent>

    private let continuation: AsyncStream<EngineEvent>.Continuation
    private let controller: WebPlayerController

    @MainActor
    public init() {
        var captured: AsyncStream<EngineEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
        self.controller = WebPlayerController(continuation: captured)
    }

    deinit {
        continuation.finish()
    }

    @MainActor
    public func attachToVisibleSurface(_ container: UIView) {
        controller.attachToVisibleSurface(container)
    }

    @MainActor
    public func detachFromVisibleSurface(_ container: UIView) {
        controller.detachFromVisibleSurface(container)
    }

    public func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
        try Task.checkCancellation()
        continuation.yield(.stateChanged(.loading, isPlaying: false))
        try await controller.loadAndPlay(videoID: binding.externalTrackID, startAt: max(0, startAt))
    }

    public func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
        // IFrame player switches track-by-track via loadAndPlay.
    }

    public func pause() async {
        await controller.pause()
        continuation.yield(.stateChanged(.ready, isPlaying: false))
    }

    public func resume() async {
        await controller.resume()
        continuation.yield(.stateChanged(.ready, isPlaying: true))
    }

    public func stop() async {
        await controller.stop()
        continuation.yield(.stateChanged(.idle, isPlaying: false))
    }

    public func seek(to time: TimeInterval) async {
        await controller.seek(to: max(0, time))
    }

    public func setPlaybackRate(_ rate: Float) async {
        let clamped = min(max(rate, 0.5), 2.0)
        await controller.setPlaybackRate(clamped)
    }
}

private final class WeakScriptProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

@MainActor
private final class WebPlayerController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private static let embedOrigin = "https://primedonut.app"

    private let continuation: AsyncStream<EngineEvent>.Continuation
    private var webView: WKWebView?
    private lazy var anchorView: UIView = {
        let view = UIView(frame: CGRect(x: 8, y: 80, width: 200, height: 200))
        view.alpha = 0.005
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        view.accessibilityElementsHidden = true
        view.backgroundColor = .clear
        return view
    }()

    private var isHostedInVisibleSurface = false
    private weak var visibleHostView: UIView?
    private var isBootstrapped = false
    private var currentVideoID: String?
    private var hasStartedCurrentVideo = false
    private var currentRate: Float = 1.0
    /// Whether the host most recently asked for playback (vs pause/stop).
    /// The embed sometimes pauses itself inside the hidden anchor view;
    /// when the intent is still "playing", the state handler resumes it
    /// natively (page timers are throttled, so a JS-only watchdog is
    /// unreliable).
    private var intentPlaying = false
    private var pendingResumeWork: DispatchWorkItem?

    private var pendingContinuation: CheckedContinuation<Void, Error>?
    private var pendingTimeoutTask: Task<Void, Never>?
    private var pendingVideoID: String?

    init(continuation: AsyncStream<EngineEvent>.Continuation) {
        self.continuation = continuation
        super.init()
    }

    func attachToVisibleSurface(_ container: UIView) {
        let wv = ensureWebView()
        isHostedInVisibleSurface = true
        visibleHostView = container
        if wv.superview !== container {
            wv.removeFromSuperview()
            wv.frame = container.bounds
            wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            wv.alpha = 1.0
            container.addSubview(wv)
        } else {
            wv.frame = container.bounds
        }
    }

    func detachFromVisibleSurface(_ container: UIView) {
        guard visibleHostView === container || webView?.superview === container else { return }
        isHostedInVisibleSurface = false
        visibleHostView = nil
        reattachToWindowAnchor()
    }

    func loadAndPlay(videoID: String, startAt: TimeInterval) async throws {
        ytDiag("YTDiag web: load \(videoID) startAt=\(startAt)")
        failPendingLoad(with: CancellationError())

        let wv = ensureWebView()
        ensureAttachedToWindowIfNeeded()
        bootstrapIfNeeded(in: wv)

        currentVideoID = videoID
        hasStartedCurrentVideo = false
        intentPlaying = true

        let rate = currentRate
        let jsCall = Self.jsCallString(function: "pdLoadVideo", args: [videoID, startAt, Double(rate)])

        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    self.pendingVideoID = videoID
                    self.pendingContinuation = cont
                    self.pendingTimeoutTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(9))
                        guard let self, !Task.isCancelled else { return }
                        if self.pendingVideoID == videoID {
                            self.continuation.yield(.stateChanged(.failed("YouTube embed timed out"), isPlaying: false))
                            self.failPendingLoad(with: PlaybackCoordinatorError.trackUnavailable(.youtubeMusic))
                        }
                    }
                    wv.evaluateJavaScript(jsCall, completionHandler: nil)
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.failPendingLoad(with: CancellationError())
                }
            }
        } catch {
            if error is CancellationError {
                throw error
            }
            continuation.yield(.stateChanged(.failed("YouTube embed unavailable"), isPlaying: false))
            throw PlaybackCoordinatorError.trackUnavailable(.youtubeMusic)
        }
    }

    func pause() {
        intentPlaying = false
        pendingResumeWork?.cancel()
        pendingResumeWork = nil
        webView?.evaluateJavaScript("window.pdPause && window.pdPause();", completionHandler: nil)
    }

    func resume() {
        intentPlaying = true
        ensureAttachedToWindowIfNeeded()
        webView?.evaluateJavaScript("window.pdResume && window.pdResume();", completionHandler: nil)
    }

    func stop() {
        intentPlaying = false
        pendingResumeWork?.cancel()
        pendingResumeWork = nil
        failPendingLoad(with: CancellationError())
        currentVideoID = nil
        hasStartedCurrentVideo = false
        webView?.evaluateJavaScript("window.pdStop && window.pdStop();", completionHandler: nil)
    }

    func seek(to time: TimeInterval) {
        let jsCall = Self.jsCallString(function: "pdSeek", args: [time])
        webView?.evaluateJavaScript(jsCall, completionHandler: nil)
    }

    func setPlaybackRate(_ rate: Float) {
        currentRate = rate
        let jsCall = Self.jsCallString(function: "pdSetRate", args: [Double(rate)])
        webView?.evaluateJavaScript(jsCall, completionHandler: nil)
    }

    // MARK: - WKWebView Setup & Anchoring

    private func ensureWebView() -> WKWebView {
        if let existing = webView {
            return existing
        }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = false

        let proxy = WeakScriptProxy(target: self)
        config.userContentController.add(proxy, name: "ytBridge")

        let created = WKWebView(frame: anchorView.bounds, configuration: config)
        created.isOpaque = false
        created.backgroundColor = .clear
        created.scrollView.isScrollEnabled = false
        created.isUserInteractionEnabled = false
        created.navigationDelegate = self
        self.webView = created
        return created
    }

    private func ensureAttachedToWindowIfNeeded() {
        guard !isHostedInVisibleSurface else { return }
        reattachToWindowAnchor()
    }

    private func reattachToWindowAnchor() {
        guard !isHostedInVisibleSurface, let wv = webView else { return }
        if let keyWindow = activeWindow() {
            if anchorView.superview !== keyWindow {
                anchorView.removeFromSuperview()
                keyWindow.addSubview(anchorView)
            }
            keyWindow.bringSubviewToFront(anchorView)
        }
        if wv.superview !== anchorView {
            wv.removeFromSuperview()
            wv.frame = anchorView.bounds
            wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            wv.alpha = 1.0
            anchorView.addSubview(wv)
        }
    }

    private func activeWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let key = scene.windows.first(where: \.isKeyWindow) {
                return key
            }
        }
        return scenes.first?.windows.first
    }

    private func bootstrapIfNeeded(in wv: WKWebView) {
        guard !isBootstrapped else { return }
        isBootstrapped = true
        if let originURL = URL(string: Self.embedOrigin) {
            wv.loadHTMLString(Self.playerHTML, baseURL: originURL)
        }
    }

    private func succeedPendingLoad(for videoID: String) {
        guard pendingVideoID == videoID, let cont = pendingContinuation else { return }
        ytDiag("YTDiag web: load succeeded for \(videoID)")
        pendingContinuation = nil
        pendingVideoID = nil
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = nil
        hasStartedCurrentVideo = true
        continuation.yield(.stateChanged(.ready, isPlaying: true))
        cont.resume(returning: ())
    }

    private func failPendingLoad(with error: Error, matchingVideoID: String? = nil) {
        if let matchingVideoID, pendingVideoID != matchingVideoID {
            return
        }
        guard let cont = pendingContinuation else { return }
        pendingContinuation = nil
        pendingVideoID = nil
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = nil
        cont.resume(throwing: error)
    }

    // MARK: - WKScriptMessageHandler & WKNavigationDelegate

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let event = body["event"] as? String else {
            return
        }
        let msgVideoID = body["videoId"] as? String ?? currentVideoID

        switch event {
        case "state":
            let ytState = body["state"] as? Int ?? -1
            let time = (body["time"] as? Double) ?? 0
            let duration = (body["duration"] as? Double) ?? 0
            ytDiag("YTDiag web: state=\(ytState) time=\(time) duration=\(duration) video=\(msgVideoID ?? "-")")

            guard msgVideoID == currentVideoID else { return }
            switch ytState {
            case 1: // PLAYING
                if pendingContinuation != nil, let vid = msgVideoID {
                    succeedPendingLoad(for: vid)
                } else if hasStartedCurrentVideo {
                    continuation.yield(.stateChanged(.ready, isPlaying: true))
                }
                if duration > 0 {
                    continuation.yield(.progress(currentTime: max(0, time), duration: duration))
                }
            case 2: // PAUSED
                if hasStartedCurrentVideo && intentPlaying {
                    // The embed paused itself although playback is wanted
                    // (observed BUFFERING -> PAUSED cycles). Resume natively
                    // and don't surface a paused state for a self-pause.
                    ytDiag("YTDiag web: self-pause detected, scheduling native resume")
                    pendingResumeWork?.cancel()
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, self.intentPlaying else { return }
                        self.webView?.evaluateJavaScript(
                            "window.pdResume && window.pdResume();",
                            completionHandler: nil
                        )
                    }
                    pendingResumeWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
                } else if hasStartedCurrentVideo {
                    continuation.yield(.stateChanged(.ready, isPlaying: false))
                } else {
                    ytDiag("YTDiag web: paused before load-start intent=\(intentPlaying)")
                }
            case 0: // ENDED
                if hasStartedCurrentVideo {
                    hasStartedCurrentVideo = false
                    continuation.yield(.didFinishTrack)
                }
            default:
                break
            }

        case "progress":
            guard msgVideoID == currentVideoID else { return }
            let time = (body["time"] as? Double) ?? 0
            let duration = (body["duration"] as? Double) ?? 0
            let ytState = body["state"] as? Int ?? -1

            if pendingContinuation != nil,
               let vid = msgVideoID,
               (ytState == 1 || time > 0.05) {
                succeedPendingLoad(for: vid)
            }
            if hasStartedCurrentVideo && (ytState == 1 || time > 0) {
                continuation.yield(.progress(currentTime: max(0, time), duration: max(0, duration)))
            }

        case "error":
            let code = body["code"] as? Int ?? -1
            ytDiag("YTDiag web: embed error code=\(code) video=\(msgVideoID ?? "-")")
            let errMessage = "YouTube embed error (\(code))"
            guard msgVideoID == currentVideoID || msgVideoID == nil else { return }
            if pendingContinuation != nil {
                continuation.yield(.stateChanged(.failed(errMessage), isPlaying: false))
                failPendingLoad(
                    with: PlaybackCoordinatorError.trackUnavailable(.youtubeMusic),
                    matchingVideoID: msgVideoID
                )
            } else if hasStartedCurrentVideo {
                continuation.yield(.stateChanged(.failed(errMessage), isPlaying: false))
            }

        default:
            break
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ytDiag("YTDiag web: web content process terminated")
        isBootstrapped = false
        hasStartedCurrentVideo = false
        failPendingLoad(with: PlaybackCoordinatorError.trackUnavailable(.youtubeMusic))
        continuation.yield(.stateChanged(.failed("YouTube web player terminated"), isPlaying: false))
    }

    // MARK: - JS Helpers

    private static func jsCallString(function: String, args: [Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: args),
              let jsonArray = String(data: data, encoding: .utf8),
              jsonArray.count >= 2 else {
            return "window.\(function) && window.\(function)();"
        }
        let inner = String(jsonArray.dropFirst().dropLast())
        return "window.\(function) && window.\(function)(\(inner));"
    }

    private static let playerHTML: String = """
    <!doctype html>
    <html>
    <head>
      <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
      <meta name="referrer" content="strict-origin-when-cross-origin">
      <style>
        html, body, #player {
          margin: 0;
          padding: 0;
          width: 100%;
          height: 100%;
          background: #000;
          overflow: hidden;
        }
      </style>
    </head>
    <body>
      <div id="player"></div>
      <script>
        // The host web view is effectively invisible (tiny, nearly
        // transparent). If the page reports itself hidden, the embed pauses
        // itself shortly after every buffering cycle, which sounds like
        // burst-and-stall playback — so always report visible.
        try {
          Object.defineProperty(document, "visibilityState", { get: function() { return "visible"; } });
          Object.defineProperty(document, "hidden", { get: function() { return false; } });
        } catch (err) {}
        var player = null;
        var playerReady = false;
        var pendingLoad = null;
        var activeVideoId = null;
        var wantPlaying = false;
        var desiredRate = 1.0;
        var progressTimer = null;

        function post(obj) {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ytBridge) {
            window.webkit.messageHandlers.ytBridge.postMessage(obj);
          }
        }

        function startVideo(videoId, startSeconds, rate) {
          activeVideoId = videoId;
          wantPlaying = true;
          desiredRate = rate || 1.0;
          if (!playerReady || !player) {
            pendingLoad = { videoId: videoId, startSeconds: startSeconds || 0, rate: desiredRate };
            return;
          }
          pendingLoad = null;
          try {
            player.loadVideoById({ videoId: videoId, startSeconds: startSeconds || 0 });
            if (player.setPlaybackQuality) { player.setPlaybackQuality("medium"); }
            if (player.setPlaybackRate) { player.setPlaybackRate(desiredRate); }
            player.playVideo();
          } catch (err) {
            post({ event: "error", videoId: activeVideoId, code: -2 });
          }
        }

        window.pdLoadVideo = function(videoId, startSeconds, rate) {
          startVideo(videoId, startSeconds, rate);
        };
        window.pdPause = function() {
          wantPlaying = false;
          if (playerReady && player && player.pauseVideo) { player.pauseVideo(); }
        };
        window.pdResume = function() {
          wantPlaying = true;
          if (playerReady && player && player.playVideo) { player.playVideo(); }
        };
        window.pdStop = function() {
          wantPlaying = false;
          pendingLoad = null;
          activeVideoId = null;
          if (playerReady && player && player.stopVideo) { player.stopVideo(); }
        };
        window.pdSeek = function(seconds) {
          if (playerReady && player && player.seekTo) { player.seekTo(Math.max(0, seconds || 0), true); }
        };
        window.pdSetRate = function(rate) {
          desiredRate = rate || 1.0;
          if (playerReady && player && player.setPlaybackRate) { player.setPlaybackRate(desiredRate); }
        };

        function onYouTubeIframeAPIReady() {
          var initLoad = pendingLoad;
          var initId = initLoad ? initLoad.videoId : "";
          player = new YT.Player("player", {
            videoId: initId,
            playerVars: {
              autoplay: 1,
              playsinline: 1,
              controls: 0,
              rel: 0,
              modestbranding: 1,
              fs: 0,
              iv_load_policy: 3,
              disablekb: 1,
              origin: "\(embedOrigin)",
              widget_referrer: "\(embedOrigin)"
            },
            events: {
              onReady: function() {
                playerReady = true;
                if (!progressTimer) {
                  progressTimer = setInterval(function() {
                    if (player && playerReady && player.getCurrentTime && activeVideoId) {
                      var t = player.getCurrentTime() || 0;
                      var d = player.getDuration() || 0;
                      var st = player.getPlayerState ? player.getPlayerState() : -1;
                      post({ event: "progress", videoId: activeVideoId, time: t, duration: d, state: st });
                    }
                  }, 250);
                }
                if (pendingLoad) {
                  var next = pendingLoad;
                  pendingLoad = null;
                  if (initId && next.videoId === initId) {
                    if (next.startSeconds > 0 && player.seekTo) {
                      player.seekTo(next.startSeconds, true);
                    }
                    if (player.setPlaybackRate) { player.setPlaybackRate(next.rate || 1.0); }
                    player.playVideo();
                  } else {
                    startVideo(next.videoId, next.startSeconds, next.rate);
                  }
                }
              },
              onStateChange: function(e) {
                var t = (player && player.getCurrentTime) ? (player.getCurrentTime() || 0) : 0;
                var d = (player && player.getDuration) ? (player.getDuration() || 0) : 0;
                if (e.data === 5 && wantPlaying && player && player.playVideo) {
                  player.playVideo();
                }
                if (e.data === 2 && wantPlaying && player && player.playVideo) {
                  // The embed paused itself even though playback is wanted
                  // (observed: BUFFERING -> PAUSED cycles ~1s apart).
                  // Resume immediately instead of surfacing a pause.
                  setTimeout(function() {
                    if (wantPlaying && player && player.getPlayerState && player.getPlayerState() === 2) {
                      player.playVideo();
                    }
                  }, 120);
                }
                post({ event: "state", videoId: activeVideoId, state: e.data, time: t, duration: d });
              },
              onError: function(e) {
                post({ event: "error", videoId: activeVideoId, code: e.data });
              }
            }
          });
        }
      </script>
      <script src="https://www.youtube.com/iframe_api" onerror="post({event:'error',code:-1});"></script>
    </body>
    </html>
    """
}

/// Composite YouTube Music engine.
///
/// Prefers the direct audio-only stream (InnerTube itag 140 resolved by
/// `YouTubeMusicProvider`) played through `AVPlayerEngine`. That path carries
/// audio only, avoids the WKWebView video embed entirely, and does not suffer
/// from WebKit media throttling, which made embed playback stutter. Falls back
/// to the WKWebView embed engine when no direct stream is available for a
/// video or the stream fails to load.
public final class YouTubePlaybackEngine: PlaybackEngine, @unchecked Sendable {
    public let platform: MusicPlatform = .youtubeMusic
    public let capabilities: EngineCapabilities = [.playPauseSeek, .variableSpeed, .backgroundAudio]
    public var requiresDirectStreamURL: Bool { false }
    public let events: AsyncStream<EngineEvent>

    private enum ActiveTransport {
        case none
        case directAV
        case webEmbed
    }

    private let continuation: AsyncStream<EngineEvent>.Continuation
    private let provider: YouTubeMusicProvider
    private let webEngine: YouTubeWebPlayerEngine
    private let stateLock = NSLock()
    private var activeTransport: ActiveTransport = .none
    // Direct-stream recovery state: if the AVPlayer item fails *after* a
    // successful load (expired/forbidden stream, undecodable segment), the
    // composite retries once through the web embed at the last position
    // instead of surfacing the failure.
    private var lastBinding: TrackSourceBinding?
    private var lastPosition: TimeInterval = 0
    private var isDirectLoadInFlight = false
    private var directLoadCompleted = false
    private var didAutoFallback = false

    private lazy var avEngine: AVPlayerEngine = {
        let engine = AVPlayerEngine(platform: .youtubeMusic)
        // googlevideo stream URLs are issued to the InnerTube iOS client;
        // fetching them with AVPlayer's default User-Agent gets range
        // requests rejected, which sounds like burst-and-stall stuttering.
        engine.httpHeaderFields = ["User-Agent": YouTubeMusicProvider.iosPlayerUserAgent]
        Task { [weak self] in
            for await event in engine.events {
                guard let self else { return }
                self.handleDirectEvent(event)
            }
        }
        return engine
    }()

    private func handleDirectEvent(_ event: EngineEvent) {
        enum Action {
            case forward
            case swallow
            case fallbackToWeb(TrackSourceBinding, TimeInterval)
        }
        let action: Action = stateLock.withLock {
            guard activeTransport == .directAV else { return .swallow }
            switch event {
            case .progress(let currentTime, _):
                lastPosition = currentTime
                return .forward
            case .stateChanged(.failed, _):
                if isDirectLoadInFlight {
                    // loadAndPlay's own fallback decision is still pending.
                    return .swallow
                }
                if directLoadCompleted, !didAutoFallback, let binding = lastBinding {
                    didAutoFallback = true
                    activeTransport = .webEmbed
                    return .fallbackToWeb(binding, lastPosition)
                }
                return .forward
            default:
                return .forward
            }
        }
        switch action {
        case .forward:
            continuation.yield(event)
        case .swallow:
            break
        case .fallbackToWeb(let binding, let position):
            ytDiag("YTDiag composite: direct stream failed mid-play at \(position) — auto-falling back to web embed")
            Task { [weak self] in
                guard let self else { return }
                try? await self.webEngine.loadAndPlay(binding: binding, startAt: position)
            }
        }
    }

    @MainActor
    public init(provider: YouTubeMusicProvider, webEngine: YouTubeWebPlayerEngine) {
        self.provider = provider
        self.webEngine = webEngine
        var captured: AsyncStream<EngineEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured

        Task { [weak self] in
            for await event in webEngine.events {
                guard let self else { return }
                let isActive = self.stateLock.withLock { self.activeTransport == .webEmbed }
                if isActive {
                    self.continuation.yield(event)
                }
            }
        }
    }

    deinit {
        continuation.finish()
    }

    public func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
        try Task.checkCancellation()
        continuation.yield(.stateChanged(.loading, isPlaying: false))

        // Preferred path: direct audio-only stream through AVPlayer.
        if let url = try? await provider.resolvePlayableStreamURL(
            externalTrackID: binding.externalTrackID,
            quality: .exhigh
        ) {
            // Diagnostic probe: fetch the first bytes with URLSession using
            // the same client identity, to distinguish "server refuses the
            // stream" (403/redirect) from "AVPlayer asset loader fails".
            let queryNames = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.map(\.name).sorted().joined(separator: ",") ?? "?"
            ytDiag("YTDiag streamURL: host=\(url.host ?? "?") len=\(url.absoluteString.count) queryKeys=\(queryNames)")
            var probeRequest = URLRequest(url: url)
            probeRequest.setValue(YouTubeMusicProvider.iosPlayerUserAgent, forHTTPHeaderField: "User-Agent")
            probeRequest.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
            do {
                let (_, probeResponse) = try await URLSession.shared.data(for: probeRequest)
                if let http = probeResponse as? HTTPURLResponse {
                    ytDiag("YTDiag probe: status=\(http.statusCode) mime=\(http.mimeType ?? "?") finalHost=\(http.url?.host ?? "?")")
                } else {
                    ytDiag("YTDiag probe: non-HTTP response \(type(of: probeResponse))")
                }
            } catch {
                let nsError = error as NSError
                ytDiag("YTDiag probe: request failed domain=\(nsError.domain) code=\(nsError.code) desc=\(nsError.localizedDescription)")
            }

            var direct = binding
            direct.streamURLString = url.absoluteString
            stateLock.withLock {
                activeTransport = .directAV
                lastBinding = binding
                lastPosition = startAt
                isDirectLoadInFlight = true
                directLoadCompleted = false
                didAutoFallback = false
            }
            do {
                try await avEngine.loadAndPlay(binding: direct, startAt: startAt)
                stateLock.withLock {
                    isDirectLoadInFlight = false
                    directLoadCompleted = true
                }
                ytDiag("YTDiag composite: direct stream playing for \(binding.externalTrackID)")
                return
            } catch is CancellationError {
                stateLock.withLock { isDirectLoadInFlight = false }
                throw CancellationError()
            } catch {
                stateLock.withLock { isDirectLoadInFlight = false }
                ytDiag("YTDiag composite: direct load failed (\(error.localizedDescription)) — falling back to web embed")
                // Stream refused or failed fast — fall through to the web embed.
            }
        } else {
            ytDiag("YTDiag composite: no direct stream for \(binding.externalTrackID) — using web embed")
        }

        // Fallback path: WKWebView IFrame embed.
        stateLock.withLock { activeTransport = .webEmbed }
        try await webEngine.loadAndPlay(binding: binding, startAt: startAt)
    }

    public func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
        // Only the AVPlayer transport can queue ahead, and only when every
        // binding already carries a stream URL; otherwise the coordinator
        // advances track-by-track through loadAndPlay.
        guard stateLock.withLock({ activeTransport }) == .directAV,
              bindings.allSatisfy({ $0.streamURLString?.isEmpty == false }) else {
            return
        }
        await avEngine.enqueueSameEngineBatch(bindings)
    }

    public func pause() async {
        switch stateLock.withLock({ activeTransport }) {
        case .directAV:
            await avEngine.pause()
        case .webEmbed:
            await webEngine.pause()
        case .none:
            break
        }
    }

    public func resume() async {
        switch stateLock.withLock({ activeTransport }) {
        case .directAV:
            await avEngine.resume()
        case .webEmbed:
            await webEngine.resume()
        case .none:
            break
        }
    }

    public func stop() async {
        let transport = stateLock.withLock { () -> ActiveTransport in
            let current = activeTransport
            activeTransport = .none
            isDirectLoadInFlight = false
            directLoadCompleted = false
            didAutoFallback = false
            lastBinding = nil
            lastPosition = 0
            return current
        }
        switch transport {
        case .directAV:
            await avEngine.stop()
        case .webEmbed:
            await webEngine.stop()
        case .none:
            break
        }
    }

    public func seek(to time: TimeInterval) async {
        switch stateLock.withLock({ activeTransport }) {
        case .directAV:
            await avEngine.seek(to: time)
        case .webEmbed:
            await webEngine.seek(to: time)
        case .none:
            break
        }
    }

    public func setPlaybackRate(_ rate: Float) async {
        switch stateLock.withLock({ activeTransport }) {
        case .directAV:
            await avEngine.setPlaybackRate(rate)
        case .webEmbed:
            await webEngine.setPlaybackRate(rate)
        case .none:
            break
        }
    }
}

/// Bundled userscript: "YouTube去廣告" (youtube-adb) v6.21 by iamfugui,
/// MIT license, Greasy Fork script 459541 — installed at Diego's request
/// on 2026-12-09. Reviewed before bundling: it only manipulates the DOM
/// (hides ad UI, clicks skip buttons, fast-forwards ad segments, removes
/// premium / anti-adblock popups); it makes no network requests and never
/// reads cookies or storage.
private enum YouTubeAdBlockScript {
    static let source = """
// ==UserScript==
// @name         youtube-adb
// @name:zh-CN   YouTube去广告
// @name:zh-TW   YouTube去廣告
// @name:zh-HK   YouTube去廣告
// @name:zh-MO   YouTube去廣告
// @namespace    https://github.com/iamfugui/youtube-adb
// @version      6.21
// @description         A script to remove YouTube ads, including static ads and video ads, without interfering with the network and ensuring safety.
// @description:zh-CN   脚本用于移除YouTube广告，包括静态广告和视频广告。不会干扰网络，安全。
// @description:zh-TW   腳本用於移除 YouTube 廣告，包括靜態廣告和視頻廣告。不會干擾網路，安全。
// @description:zh-HK   腳本用於移除 YouTube 廣告，包括靜態廣告和視頻廣告。不會干擾網路，安全。
// @description:zh-MO   腳本用於移除 YouTube 廣告，包括靜態廣告和視頻廣告。不會干擾網路，安全。
// @match        *://*.youtube.com/*
// @exclude      *://accounts.youtube.com/*
// @exclude      *://www.youtube.com/live_chat_replay*
// @exclude      *://www.youtube.com/persist_identity*
// @icon         https://www.google.com/s2/favicons?sz=64&domain=YouTube.com
// @grant        none
// @license MIT
// @downloadURL https://update.greasyfork.org/scripts/459541/YouTube%E5%8E%BB%E5%B9%BF%E5%91%8A.user.js
// @updateURL https://update.greasyfork.org/scripts/459541/YouTube%E5%8E%BB%E5%B9%BF%E5%91%8A.meta.js
// ==/UserScript==

(function() {
    `use strict`;

    let video;
    //界面广告选择器
    const cssSelectorArr = [
        `#masthead-ad`,//首页顶部横幅广告.
        `ytd-rich-item-renderer.style-scope.ytd-rich-grid-row #content:has(.ytd-display-ad-renderer)`,//首页视频排版广告.
        `.video-ads.ytp-ad-module`,//播放器底部广告.
        `tp-yt-paper-dialog:has(yt-mealbar-promo-renderer)`,//播放页会员促销广告.
        `ytd-engagement-panel-section-list-renderer[target-id="engagement-panel-ads"]`,//播放页右上方推荐广告.
        `#related #player-ads`,//播放页评论区右侧推广广告.
        `#related ytd-ad-slot-renderer`,//播放页评论区右侧视频排版广告.
        `ytd-ad-slot-renderer`,//搜索页广告.
        `yt-mealbar-promo-renderer`,//播放页会员推荐广告.
        `ytd-popup-container:has(a[href="/premium"])`,//会员拦截广告
        `ad-slot-renderer`,//M播放页第三方推荐广告
        `ytm-companion-ad-renderer`,//M可跳过的视频广告链接处
    ];
    window.dev=false;//开发使用

    /**
    * 将标准时间格式化
    * @param {Date} time 标准时间
    * @param {String} format 格式
    * @return {String}
    */
    function moment(time) {
        // 获取年⽉⽇时分秒
        let y = time.getFullYear()
        let m = (time.getMonth() + 1).toString().padStart(2, `0`)
        let d = time.getDate().toString().padStart(2, `0`)
        let h = time.getHours().toString().padStart(2, `0`)
        let min = time.getMinutes().toString().padStart(2, `0`)
        let s = time.getSeconds().toString().padStart(2, `0`)
        return `${y}-${m}-${d} ${h}:${min}:${s}`
    }

    /**
    * 输出信息
    * @param {String} msg 信息
    * @return {undefined}
    */
    function log(msg) {
        if(!window.dev){
            return false;
        }
        console.log(window.location.href);
        console.log(`${moment(new Date())}  ${msg}`);
    }

    /**
    * 设置运行标志
    * @param {String} name
    * @return {undefined}
    */
    function setRunFlag(name){
        let style = document.createElement(`style`);
        style.id = name;
        (document.head || document.body).appendChild(style);//将节点附加到HTML.
    }

    /**
    * 获取运行标志
    * @param {String} name
    * @return {undefined|Element}
    */
    function getRunFlag(name){
        return document.getElementById(name);
    }

    /**
    * 检查是否设置了运行标志
    * @param {String} name
    * @return {Boolean}
    */
    function checkRunFlag(name){
        if(getRunFlag(name)){
            return true;
        }else{
            setRunFlag(name)
            return false;
        }
    }

    /**
    * 生成去除广告的css元素style并附加到HTML节点上
    * @param {String} styles 样式文本
    * @return {undefined}
    */
    function generateRemoveADHTMLElement(id) {
        //如果已经设置过,退出.
        if (checkRunFlag(id)) {
            log(`屏蔽页面广告节点已生成`);
            return false
        }

        //设置移除广告样式.
        let style = document.createElement(`style`);//创建style元素.
        (document.head || document.body).appendChild(style);//将节点附加到HTML.
        style.appendChild(document.createTextNode(generateRemoveADCssText(cssSelectorArr)));//附加样式节点到元素节点.
        log(`生成屏蔽页面广告节点成功`);
    }

    /**
    * 生成去除广告的css文本
    * @param {Array} cssSelectorArr 待设置css选择器数组
    * @return {String}
    */
    function generateRemoveADCssText(cssSelectorArr){
        cssSelectorArr.forEach((selector,index)=>{
            cssSelectorArr[index]=`${selector}{display:none!important}`;//遍历并设置样式.
        });
        return cssSelectorArr.join(` `);//拼接成字符串.
    }

    /**
    * 触摸事件
    * @return {undefined}
    */
    function nativeTouch(){
        // 创建 Touch 对象
        let touch = new Touch({
            identifier: Date.now(),
            target: this,
            clientX: 12,
            clientY: 34,
            radiusX: 56,
            radiusY: 78,
            rotationAngle: 0,
            force: 1
        });

        // 创建 TouchEvent 对象
        let touchStartEvent = new TouchEvent(`touchstart`, {
            bubbles: true,
            cancelable: true,
            view: window,
            touches: [touch],
            targetTouches: [touch],
            changedTouches: [touch]
        });

        // 分派 touchstart 事件到目标元素
        this.dispatchEvent(touchStartEvent);

        // 创建 TouchEvent 对象
        let touchEndEvent = new TouchEvent(`touchend`, {
            bubbles: true,
            cancelable: true,
            view: window,
            touches: [],
            targetTouches: [],
            changedTouches: [touch]
        });

        // 分派 touchend 事件到目标元素
        this.dispatchEvent(touchEndEvent);
    }


    /**
    * 获取dom
    * @return {undefined}
    */
    function getVideoDom(){
        video = document.querySelector(`.ad-showing video`) || document.querySelector(`video`);
    }


    /**
    * 自动播放
    * @return {undefined}
    */
    function playAfterAd(){
        if(video.paused && video.currentTime<1){
            video.play();
            log(`自动播放视频`);
        }
    }


    /**
    * 移除YT拦截广告拦截弹窗并且关闭关闭遮罩层
    * @return {undefined}
    */
    function closeOverlay(){
        //移除YT拦截广告拦截弹窗
        const premiumContainers = [...document.querySelectorAll(`ytd-popup-container`)];
        const matchingContainers = premiumContainers.filter(container => container.querySelector(`a[href="/premium"]`));

        if(matchingContainers.length>0){
            matchingContainers.forEach(container => container.remove());
            log(`移除YT拦截器`);
        }

        // 获取所有具有指定标签的元素
        const backdrops = document.querySelectorAll(`tp-yt-iron-overlay-backdrop`);
        // 查找具有特定样式的元素
        const targetBackdrop = Array.from(backdrops).find(
            (backdrop) => backdrop.style.zIndex === `2201`
        );
        // 如果找到该元素，清空其类并移除 open 属性
        if (targetBackdrop) {
            targetBackdrop.className = ``; // 清空所有类
            targetBackdrop.removeAttribute(`opened`); // 移除 open 属性
            log(`关闭遮罩层`);
        }
    }


    /**
    * 跳过广告
    * @return {undefined}
    */
    function skipAd(mutationsList, observer) {
        const skipButton = document.querySelector(`.ytp-ad-skip-button`) || document.querySelector(`.ytp-skip-ad-button`) || document.querySelector(`.ytp-ad-skip-button-modern`);
        const shortAdMsg = document.querySelector(`.video-ads.ytp-ad-module .ytp-ad-player-overlay`) || document.querySelector(`.ytp-ad-button-icon`);

        if((skipButton || shortAdMsg) && window.location.href.indexOf(`https://m.youtube.com/`) === -1){ //移动端静音有bug
            video.muted = true;
        }

        if(skipButton){
            const delayTime = 0.5;
            setTimeout(skipAd,delayTime*1000);//如果click和call没有跳过更改，直接更改广告时间
            if(video.currentTime>delayTime){
                video.currentTime = video.duration;//强制
                log(`特殊账号跳过按钮广告`);
                return;
            }
            skipButton.click();//PC
            nativeTouch.call(skipButton);//Phone
            log(`按钮跳过广告`);
        }else if(shortAdMsg){
            video.currentTime = video.duration;//强制
            log(`强制结束了该广告`);
        }

    }

    /**
    * 去除播放中的广告
    * @return {undefined}
    */
    function removePlayerAD(id){
        //如果已经在运行,退出.
        if (checkRunFlag(id)) {
            log(`去除播放中的广告功能已在运行`);
            return false
        }

        //监听视频中的广告并处理
        const targetNode = document.body;//直接监听body变动
        const config = {childList: true, subtree: true };// 监听目标节点本身与子树下节点的变动
        const observer = new MutationObserver(()=>{getVideoDom();closeOverlay();skipAd();playAfterAd();});//处理视频广告相关
        observer.observe(targetNode, config);// 以上述配置开始观察广告节点
        log(`运行去除播放中的广告功能成功`);
    }

    /**
    * main函数
    */
    function main(){
        generateRemoveADHTMLElement(`removeADHTMLElement`);//移除界面中的广告.
        removePlayerAD(`removePlayerAD`);//移除播放中的广告.
    }

    if (document.readyState === `loading`) {
        document.addEventListener(`DOMContentLoaded`, main);// 此时加载尚未完成
        log(`YouTube去广告脚本即将调用:`);
    } else {
        main();// 此时`DOMContentLoaded` 已经被触发
        log(`YouTube去广告脚本快速调用:`);
    }

    let resumeVideo = () => {
        const videoelem = document.body.querySelector('video.html5-main-video')
        if (videoelem && videoelem.paused) {
             console.log('resume video')
             videoelem.play()
        }
    }

    let removePop = node => {
        const elpopup = node.querySelector('.ytd-popup-container > .ytd-popup-container > .ytd-enforcement-message-view-model')

        if (elpopup) {
            elpopup.parentNode.remove()
            console.log('remove popup', elpopup)
            const bdelems = document
                .getElementsByTagName('tp-yt-iron-overlay-backdrop')
            for (var x = (bdelems || []).length; x--;)
                bdelems[x].remove()
            resumeVideo()
        }

        if (node.tagName.toLowerCase() === 'tp-yt-iron-overlay-backdrop') {
            node.remove()
            resumeVideo()
            console.log('remove backdrop', node)
        }
    }

    let obs = new MutationObserver(mutations => mutations.forEach(mutation => {
        if (mutation.type === 'childList') {
            Array.from(mutation.addedNodes)
                .filter(node => node.nodeType === 1)
                .map(node => removePop(node))
        }
    }))

    // have the observer observe foo for changes in children
    obs.observe(document.body, {
        childList: true,
        subtree: true
    })
})();
"""
}

// MARK: - YouTube Music *site* player (experiment, 2026-12-09)
//
// Alternative to the IFrame embed: loads the real music.youtube.com web
// app in a full-size WKWebView hosted at the back of the key window, with
// a desktop Safari user agent and the user's stored YouTube cookies
// injected, and drives the page's <video> element directly. The embed
// player self-paused inside its tiny, nearly transparent anchor view
// (BUFFERING -> PAUSED cycles); a full-size in-window web view is treated
// by WebKit like a normal browser tab. Whether playback survives the app
// going to the background is what this experiment measures: the poll logs
// the media state together with the app state to ytdiag.log.

public final class YouTubeSitePlayerEngine: PlaybackEngine, @unchecked Sendable {
    public let platform: MusicPlatform = .youtubeMusic
    public let capabilities: EngineCapabilities = [.playPauseSeek, .backgroundAudio]
    public var requiresDirectStreamURL: Bool { false }
    public let events: AsyncStream<EngineEvent>

    private let continuation: AsyncStream<EngineEvent>.Continuation
    private let cookieProvider: () -> String?
    private let controller: YouTubeSitePlayerController

    @MainActor
    public init(cookieProvider: @escaping () -> String?) {
        var captured: AsyncStream<EngineEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
        self.cookieProvider = cookieProvider
        self.controller = YouTubeSitePlayerController(continuation: captured)
    }

    deinit {
        continuation.finish()
    }

    public func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
        try Task.checkCancellation()
        continuation.yield(.stateChanged(.loading, isPlaying: false))
        try await controller.loadAndPlay(
            videoID: binding.externalTrackID,
            startAt: max(0, startAt),
            cookieString: cookieProvider()
        )
    }

    public func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
        // The site player switches track-by-track via loadAndPlay.
    }

    public func pause() async {
        await controller.pause()
        continuation.yield(.stateChanged(.ready, isPlaying: false))
    }

    public func resume() async {
        await controller.resume()
        continuation.yield(.stateChanged(.ready, isPlaying: true))
    }

    public func stop() async {
        await controller.stop()
        continuation.yield(.stateChanged(.idle, isPlaying: false))
    }

    public func seek(to time: TimeInterval) async {
        await controller.seek(to: time)
    }

    public func setPlaybackRate(_ rate: Float) async {
        await controller.setPlaybackRate(rate)
    }
}

private final class YouTubeSitePlayerController: NSObject, WKNavigationDelegate {
    private let continuation: AsyncStream<EngineEvent>.Continuation
    private var webView: WKWebView?
    private var pollTask: Task<Void, Never>?
    private var currentVideoID: String?
    private var userPaused = false
    private var cookiesInjected = false

    private static let desktopSafariUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    init(continuation: AsyncStream<EngineEvent>.Continuation) {
        self.continuation = continuation
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    @objc private func appDidEnterBackground() {
        ytDiag("YTDiag site: app entered background (videoID=\(currentVideoID ?? "-"))")
        Task { @MainActor [weak self] in
            if let snap = await self?.snapshot() {
                ytDiag("YTDiag site: at background t=\(snap.time) paused=\(snap.paused) rs=\(snap.readyState)")
            }
        }
    }

    @objc private func appWillEnterForeground() {
        ytDiag("YTDiag site: app will enter foreground (videoID=\(currentVideoID ?? "-"))")
        Task { @MainActor [weak self] in
            if let snap = await self?.snapshot() {
                ytDiag("YTDiag site: at foreground t=\(snap.time) paused=\(snap.paused) rs=\(snap.readyState)")
            }
        }
    }

    // MARK: - Web view setup

    @MainActor
    private func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.userContentController.addUserScript(
            WKUserScript(source: YouTubeAdBlockScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        )
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.customUserAgent = Self.desktopSafariUA
        wv.scrollView.isScrollEnabled = false
        if let window = Self.keyWindow() {
            wv.frame = window.bounds
            wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            wv.isUserInteractionEnabled = false
            window.insertSubview(wv, at: 0)
            ytDiag("YTDiag site: webview hosted in key window (full-size, back)")
            ytDiag("YTDiag site: adblock userscript installed (youtube-adb 6.21)")
        } else {
            ytDiag("YTDiag site: no key window available for hosting")
        }
        webView = wv
        return wv
    }

    private static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }

    @MainActor
    private func injectCookiesIfNeeded(_ cookieString: String?) async {
        guard !cookiesInjected else { return }
        cookiesInjected = true
        guard let cookieString, !cookieString.isEmpty else {
            ytDiag("YTDiag site: no stored YouTube cookie to inject")
            return
        }
        let store = WKWebsiteDataStore.default().httpCookieStore
        var names: [String] = []
        for pair in cookieString.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty,
                  let cookie = HTTPCookie(properties: [
                      .domain: ".youtube.com",
                      .path: "/",
                      .name: parts[0],
                      .value: parts[1]
                  ]) else { continue }
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                store.setCookie(cookie) { cont.resume() }
            }
            names.append(parts[0])
        }
        ytDiag("YTDiag site: injected \(names.count) cookies: \(names.joined(separator: ","))")
    }

    // MARK: - Media snapshot & commands

    private struct MediaSnapshot {
        var hasVideo = false
        var paused = true
        var ended = false
        var time: TimeInterval = 0
        var duration: TimeInterval = 0
        var readyState = 0
        var errorCode = 0
        var playError = ""
    }

    @MainActor
    private func snapshot() async -> MediaSnapshot? {
        guard let webView else { return nil }
        let js = """
        (function(){
          var v = document.querySelector('video');
          if (!v) { return JSON.stringify({hasVideo:false}); }
          return JSON.stringify({
            hasVideo: true,
            paused: v.paused,
            ended: v.ended,
            t: v.currentTime || 0,
            d: (isFinite(v.duration) ? v.duration : 0) || 0,
            rs: v.readyState || 0,
            err: (v.error ? v.error.code : 0),
            playError: window.__pdPlayError || ''
          });
        })()
        """
        guard let raw = try? await webView.evaluateJavaScript(js) as? String,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var snap = MediaSnapshot()
        snap.hasVideo = (obj["hasVideo"] as? Bool) ?? false
        snap.paused = (obj["paused"] as? Bool) ?? true
        snap.ended = (obj["ended"] as? Bool) ?? false
        snap.time = (obj["t"] as? Double) ?? 0
        snap.duration = (obj["d"] as? Double) ?? 0
        snap.readyState = (obj["rs"] as? Int) ?? 0
        snap.errorCode = (obj["err"] as? Int) ?? 0
        snap.playError = (obj["playError"] as? String) ?? ""
        return snap
    }

    @MainActor
    private func callPlay() async {
        let js = """
        (function(){
          var v = document.querySelector('video');
          if (!v) { return 'novideo'; }
          window.__pdPlayError = '';
          var p = v.play();
          if (p && p.catch) { p.catch(function(e){ window.__pdPlayError = e.name + ': ' + e.message; }); }
          return 'called';
        })()
        """
        _ = try? await webView?.evaluateJavaScript(js)
    }

    // MARK: - PlaybackEngine operations

    @MainActor
    func loadAndPlay(videoID: String, startAt: TimeInterval, cookieString: String?) async throws {
        pollTask?.cancel()
        pollTask = nil
        userPaused = false
        currentVideoID = videoID
        let wv = ensureWebView()
        await injectCookiesIfNeeded(cookieString)

        guard let url = URL(string: "https://music.youtube.com/watch?v=\(videoID)") else {
            throw PlaybackCoordinatorError.trackUnavailable(.youtubeMusic)
        }
        ytDiag("YTDiag site: load \(videoID) startAt=\(startAt)")
        wv.load(URLRequest(url: url))

        let deadline = Date().addingTimeInterval(25)
        var didSeek = false
        var lastLoggedState = ""
        while Date() < deadline {
            try Task.checkCancellation()
            if let snap = await snapshot(), snap.hasVideo {
                if !didSeek, startAt > 0, snap.duration > 0 {
                    _ = try? await wv.evaluateJavaScript("document.querySelector('video').currentTime = \(startAt);")
                    didSeek = true
                }
                let stateKey = "paused=\(snap.paused) rs=\(snap.readyState) err=\(snap.errorCode) playErr=\(snap.playError)"
                if stateKey != lastLoggedState {
                    ytDiag("YTDiag site: loading state \(stateKey) t=\(snap.time)")
                    lastLoggedState = stateKey
                }
                if snap.errorCode != 0 {
                    ytDiag("YTDiag site: media error during load code=\(snap.errorCode)")
                    throw PlaybackCoordinatorError.trackUnavailable(.youtubeMusic)
                }
                if !snap.paused, snap.readyState >= 3 {
                    ytDiag("YTDiag site: playing t=\(snap.time) duration=\(snap.duration)")
                    startPolling()
                    return
                }
                if snap.paused {
                    await callPlay()
                }
            }
            try await Task.sleep(for: .milliseconds(400))
        }
        ytDiag("YTDiag site: load timed out for \(videoID)")
        throw PlaybackCoordinatorError.trackUnavailable(.youtubeMusic)
    }

    @MainActor
    func pause() {
        userPaused = true
        webView?.evaluateJavaScript("document.querySelector('video') && document.querySelector('video').pause();", completionHandler: nil)
    }

    @MainActor
    func resume() {
        userPaused = false
        Task { @MainActor [weak self] in
            await self?.callPlay()
        }
    }

    @MainActor
    func stop() {
        userPaused = true
        pollTask?.cancel()
        pollTask = nil
        currentVideoID = nil
        webView?.evaluateJavaScript("document.querySelector('video') && document.querySelector('video').pause();", completionHandler: nil)
        webView?.load(URLRequest(url: URL(string: "about:blank")!))
    }

    @MainActor
    func seek(to time: TimeInterval) {
        webView?.evaluateJavaScript("var v=document.querySelector('video'); if(v){ v.currentTime = \(time); }", completionHandler: nil)
    }

    @MainActor
    func setPlaybackRate(_ rate: Float) {
        webView?.evaluateJavaScript("var v=document.querySelector('video'); if(v){ v.playbackRate = \(rate); }", completionHandler: nil)
    }

    // MARK: - Progress polling

    @MainActor
    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            var tick = 0
            var wasPaused = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                guard let snap = await self.snapshot(), snap.hasVideo else { continue }
                tick += 1
                if snap.duration > 0 {
                    self.continuation.yield(.progress(currentTime: snap.time, duration: snap.duration))
                }
                if tick % 5 == 0 || snap.paused != wasPaused {
                    ytDiag("YTDiag site: poll t=\(snap.time) paused=\(snap.paused) rs=\(snap.readyState) appState=\(UIApplication.shared.applicationState.rawValue) playErr=\(snap.playError)")
                }
                if snap.ended {
                    self.continuation.yield(.didFinishTrack)
                    return
                }
                if snap.errorCode != 0 {
                    ytDiag("YTDiag site: media error code=\(snap.errorCode)")
                    self.continuation.yield(.stateChanged(.failed("YTM web media error \(snap.errorCode)"), isPlaying: false))
                    return
                }
                if snap.paused != wasPaused, !self.userPaused {
                    ytDiag("YTDiag site: media \(snap.paused ? "self-paused" : "resumed") t=\(snap.time)")
                    self.continuation.yield(.stateChanged(.ready, isPlaying: !snap.paused))
                }
                wasPaused = snap.paused
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ytDiag("YTDiag site: page didFinish url=\(webView.url?.absoluteString ?? "?")")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        ytDiag("YTDiag site: page didFail domain=\(nsError.domain) code=\(nsError.code)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        ytDiag("YTDiag site: page provisional fail domain=\(nsError.domain) code=\(nsError.code)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ytDiag("YTDiag site: web content process terminated")
        continuation.yield(.stateChanged(.failed("YTM web content process terminated"), isPlaying: false))
    }
}

// MARK: - Spotify *site* player (web player; replaces App Remote, 2026-12-09)
//
// Diego's decision (2026-12-09): remove the Spotify App Remote mechanism
// entirely and play Spotify the same way as YouTube Music - drive
// open.spotify.com inside a full-size WKWebView with a desktop Safari
// identity. The App Remote engine (SpotifyPlaybackEngine) is no longer
// registered with the coordinator.
//
// Login: the web player needs a *web* session (the sp_dc cookie), which
// is unrelated to the old OAuth/App Remote tokens. When no session
// exists, loadAndPlay surfaces the web view full-screen and interactive
// so Diego can log in on open.spotify.com itself; the engine polls for
// the sp_dc cookie, then sends the web view back behind the app and
// starts the track. The default website data store persists the session
// across launches.
//
// Known risk (probe pending): full-track web playback needs EME
// (FairPlay) inside WKWebView. If that is unavailable, the web player
// may refuse playback or serve 30-second previews only - the engine
// logs media duration/errors via ytDiag ("spotify:" prefix) so the
// outcome is visible in ytdiag.log.

/// Engines that can report whether a web session (login cookie) exists;
/// the coordinator uses this to gate cross-platform fallback attempts.
public protocol WebSessionAuthenticating: AnyObject {
    func hasWebSession() async -> Bool
}

public final class SpotifySitePlayerEngine: PlaybackEngine, WebSessionAuthenticating, @unchecked Sendable {
    public let platform: MusicPlatform = .spotify
    public let capabilities: EngineCapabilities = [.playPauseSeek, .backgroundAudio]
    public var requiresDirectStreamURL: Bool { false }
    public let events: AsyncStream<EngineEvent>

    private let continuation: AsyncStream<EngineEvent>.Continuation
    private let controller: SpotifySitePlayerController

    @MainActor
    public init() {
        var captured: AsyncStream<EngineEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
        self.controller = SpotifySitePlayerController(continuation: captured)
    }

    deinit {
        continuation.finish()
    }

    public func hasWebSession() async -> Bool {
        await controller.hasSpotifySession()
    }

    public func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws {
        try Task.checkCancellation()
        continuation.yield(.stateChanged(.loading, isPlaying: false))
        try await controller.loadAndPlay(
            trackID: binding.externalTrackID,
            startAt: max(0, startAt)
        )
    }

    public func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async {
        // The site player switches track-by-track via loadAndPlay.
    }

    public func pause() async {
        await controller.pause()
        continuation.yield(.stateChanged(.ready, isPlaying: false))
    }

    public func resume() async {
        await controller.resume()
        continuation.yield(.stateChanged(.ready, isPlaying: true))
    }

    public func stop() async {
        await controller.stop()
        continuation.yield(.stateChanged(.idle, isPlaying: false))
    }

    public func seek(to time: TimeInterval) async {
        await controller.seek(to: time)
    }

    public func setPlaybackRate(_ rate: Float) async {
        await controller.setPlaybackRate(rate)
    }
}

@MainActor
private final class SpotifySitePlayerController: NSObject, WKNavigationDelegate {
    private let continuation: AsyncStream<EngineEvent>.Continuation
    private var webView: WKWebView?
    private var currentTrackID: String?
    private var intentPlaying = false
    private var userPaused = false
    private var pollTask: Task<Void, Never>?
    private var loginButton: UIButton?
    private var navContinuation: CheckedContinuation<Bool, Never>?

    init(continuation: AsyncStream<EngineEvent>.Continuation) {
        self.continuation = continuation
        super.init()
    }

    // MARK: session

    func hasSpotifySession() async -> Bool {
        await withCheckedContinuation { cont in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                let found = cookies.contains { $0.name == "sp_dc" && $0.domain.contains("spotify.com") }
                cont.resume(returning: found)
            }
        }
    }

    // MARK: web view hosting

    private func ensureWebView() {
        guard webView == nil else { return }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
        wv.navigationDelegate = self
        wv.isUserInteractionEnabled = false
        if let window = Self.keyWindow() {
            wv.frame = window.bounds
            wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.insertSubview(wv, at: 0)
            ytDiag("YTDiag spotify: webview hosted in key window (full-size, back)")
        } else {
            ytDiag("YTDiag spotify: NO KEY WINDOW - webview not hosted")
        }
        webView = wv
    }

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
            ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first
    }

    // MARK: login mode

    private func enterLoginMode() {
        guard let wv = webView, let window = wv.superview else { return }
        window.bringSubviewToFront(wv)
        wv.isUserInteractionEnabled = true
        let button = UIButton(type: .system)
        button.setTitle("登入完成", for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        button.backgroundColor = .systemBlue
        button.layer.cornerRadius = 22
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(loginDoneTapped), for: .touchUpInside)
        window.addSubview(button)
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: window.safeAreaLayoutGuide.topAnchor, constant: 10),
            button.trailingAnchor.constraint(equalTo: window.trailingAnchor, constant: -16),
            button.widthAnchor.constraint(equalToConstant: 120),
            button.heightAnchor.constraint(equalToConstant: 44)
        ])
        loginButton = button
        ytDiag("YTDiag spotify: login mode ON (webview front, interactive)")
    }

    private func exitLoginMode() {
        guard let wv = webView, let window = wv.superview else { return }
        window.sendSubviewToBack(wv)
        wv.isUserInteractionEnabled = false
        loginButton?.removeFromSuperview()
        loginButton = nil
        ytDiag("YTDiag spotify: login mode OFF")
    }

    @objc private func loginDoneTapped() {
        ytDiag("YTDiag spotify: login done button tapped")
        Task { @MainActor in
            let ok = await hasSpotifySession()
            ytDiag("YTDiag spotify: session present after done tap = \(ok)")
        }
    }

    private func waitForLogin() async -> Bool {
        guard let wv = webView else { return false }
        if wv.url?.host?.contains("spotify.com") != true {
            _ = await load(url: URL(string: "https://open.spotify.com/")!)
        }
        enterLoginMode()
        defer { exitLoginMode() }
        // Poll for the sp_dc cookie for up to 5 minutes.
        for _ in 0..<600 {
            if Task.isCancelled { return false }
            if await hasSpotifySession() {
                ytDiag("YTDiag spotify: web session detected")
                return true
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return await hasSpotifySession()
    }

    // MARK: loading

    func loadAndPlay(trackID: String, startAt: TimeInterval) async throws {
        ensureWebView()
        guard let wv = webView else {
            throw PlaybackCoordinatorError.trackUnavailable(.spotify)
        }
        pollTask?.cancel()
        pollTask = nil
        userPaused = false
        intentPlaying = true
        currentTrackID = trackID

        if !(await hasSpotifySession()) {
            ytDiag("YTDiag spotify: no web session - waiting for login")
            let ok = await waitForLogin()
            guard ok else {
                ytDiag("YTDiag spotify: login not completed")
                throw PlaybackCoordinatorError.trackUnavailable(.spotify)
            }
        }

        let url = URL(string: "https://open.spotify.com/track/\(trackID)")!
        ytDiag("YTDiag spotify: loading \(url.absoluteString)")
        _ = await load(url: url)

        var seeked = false
        var lastSnapshot = ""
        for _ in 0..<50 {
            try Task.checkCancellation()
            if let snap = await snapshot() {
                lastSnapshot = snap
                let paused = snap.contains("\"paused\":false")
                let rs = snapshotReadyState(snap)
                if snap.contains("\"hasMedia\":true") && !paused && rs >= 3 {
                    if startAt > 1 && !seeked {
                        await seek(to: startAt)
                        seeked = true
                    }
                    ytDiag("YTDiag spotify: playing \(snap)")
                    continuation.yield(.stateChanged(.ready, isPlaying: true))
                    startPolling()
                    return
                }
                if let err = snapshotError(snap) {
                    ytDiag("YTDiag spotify: media error during load \(err) snap=\(snap)")
                    throw PlaybackCoordinatorError.trackUnavailable(.spotify)
                }
            }
            _ = await callJS(Self.startPlaybackJS)
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
        ytDiag("YTDiag spotify: load timeout, last snapshot \(lastSnapshot)")
        throw PlaybackCoordinatorError.trackUnavailable(.spotify)
    }

    private func load(url: URL) async -> Bool {
        guard let wv = webView else { return false }
        let ok: Bool = await withCheckedContinuation { cont in
            navContinuation = cont
            wv.load(URLRequest(url: url))
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if let pending = self.navContinuation {
                    self.navContinuation = nil
                    pending.resume(returning: false)
                }
            }
        }
        ytDiag("YTDiag spotify: loaded \(url.absoluteString) ok=\(ok)")
        return ok
    }

    // MARK: transport

    func pause() async {
        userPaused = true
        intentPlaying = false
        _ = await callJS("const m = document.querySelector('video') || document.querySelector('audio'); if (m) m.pause(); return 'ok';")
    }

    func resume() async {
        userPaused = false
        intentPlaying = true
        _ = await callJS(Self.startPlaybackJS)
    }

    func stop() async {
        intentPlaying = false
        pollTask?.cancel()
        pollTask = nil
        _ = await callJS("const m = document.querySelector('video') || document.querySelector('audio'); if (m) m.pause(); return 'ok';")
        currentTrackID = nil
    }

    func seek(to time: TimeInterval) async {
        _ = await callJS("const m = document.querySelector('video') || document.querySelector('audio'); if (m) { try { m.currentTime = \(time); } catch (e) {} } return 'ok';")
    }

    func setPlaybackRate(_ rate: Float) async {
        _ = await callJS("const m = document.querySelector('video') || document.querySelector('audio'); if (m) m.playbackRate = \(rate); return 'ok';")
    }

    // MARK: polling

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            var tick = 0
            var resumeAttempts = 0
            while !Task.isCancelled {
                guard let self else { return }
                tick += 1
                if let snap = await self.snapshot() {
                    let paused = snap.contains("\"paused\":true")
                    let ended = snap.contains("\"ended\":true")
                    let t = self.snapshotTime(snap, key: "t") ?? 0
                    let d = self.snapshotTime(snap, key: "d") ?? 0
                    if tick % 5 == 0 || paused {
                        ytDiag("YTDiag spotify: poll t=\(t) d=\(d) paused=\(paused) ended=\(ended)")
                    }
                    if let err = self.snapshotError(snap) {
                        ytDiag("YTDiag spotify: media error \(err)")
                        self.continuation.yield(.stateChanged(.failed("Spotify web media error"), isPlaying: false))
                        return
                    }
                    if ended {
                        ytDiag("YTDiag spotify: track ended t=\(t) d=\(d)")
                        self.continuation.yield(.didFinishTrack)
                        return
                    }
                    if d > 0 {
                        self.continuation.yield(.progress(currentTime: t, duration: d))
                    }
                    if paused && self.intentPlaying && !self.userPaused {
                        resumeAttempts += 1
                        if resumeAttempts <= 5 {
                            ytDiag("YTDiag spotify: self-pause detected, resuming (attempt \(resumeAttempts))")
                            _ = await self.callJS(Self.startPlaybackJS)
                        }
                    } else if !paused {
                        resumeAttempts = 0
                    }
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    // MARK: JS helpers

    private static let snapshotJS = """
    const m = document.querySelector('video') || document.querySelector('audio');
    const btn = document.querySelector('[data-testid="control-button-playpause"]') || document.querySelector('[data-testid="play-button"]');
    return JSON.stringify({ hasMedia: !!m, tag: m ? m.tagName : '', paused: m ? m.paused : null, ended: m ? m.ended : null, t: m ? m.currentTime : 0, d: m && isFinite(m.duration) ? m.duration : 0, rs: m ? m.readyState : 0, err: m && m.error ? (m.error.code + '/' + m.error.message) : '', hasBtn: !!btn });
    """

    private static let startPlaybackJS = """
    const m = document.querySelector('video') || document.querySelector('audio');
    let acted = 'none';
    if (m && !m.paused) { acted = 'already-playing'; }
    else {
      if (m) { const p = m.play(); if (p) p.catch(function(e){}); acted = 'media.play'; }
      const btn = document.querySelector('[data-testid="control-button-playpause"]') || document.querySelector('[data-testid="play-button"]');
      if (btn && !m) { btn.click(); acted += '+btn.click'; }
    }
    return acted;
    """

    private func snapshot() async -> String? {
        await callJS(Self.snapshotJS)
    }

    private func callJS(_ js: String) async -> String? {
        guard let wv = webView else { return nil }
        do {
            let value = try await wv.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)
            if let value { return value as? String ?? String(describing: value) }
            return nil
        } catch {
            return nil
        }
    }

    private func snapshotReadyState(_ snap: String) -> Int {
        Int(snapshotTime(snap, key: "rs") ?? 0)
    }

    private func snapshotTime(_ snap: String, key: String) -> Double? {
        guard let range = snap.range(of: "\"\(key)\":") else { return nil }
        let rest = snap[range.upperBound...]
        var num = ""
        for ch in rest {
            if ch.isNumber || ch == "." || ch == "-" { num.append(ch) } else { break }
        }
        return Double(num)
    }

    private func snapshotError(_ snap: String) -> String? {
        guard let range = snap.range(of: "\"err\":\"") else { return nil }
        let rest = snap[range.upperBound...]
        var out = ""
        for ch in rest {
            if ch == "\"" { break }
            out.append(ch)
        }
        return out.isEmpty ? nil : out
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ytDiag("YTDiag spotify: didFinish \(webView.url?.absoluteString ?? "?")")
        if let cont = navContinuation {
            navContinuation = nil
            cont.resume(returning: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        ytDiag("YTDiag spotify: nav fail \((error as NSError).domain) \((error as NSError).code)")
        if let cont = navContinuation {
            navContinuation = nil
            cont.resume(returning: false)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        ytDiag("YTDiag spotify: provisional fail \((error as NSError).domain) \((error as NSError).code)")
        if let cont = navContinuation {
            navContinuation = nil
            cont.resume(returning: false)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ytDiag("YTDiag spotify: web content process terminated")
        continuation.yield(.stateChanged(.failed("Spotify web content process terminated"), isPlaying: false))
    }
}

// MARK: - Spotify web-player probe (temporary experiment, 2026-12-09)
//
// One-shot diagnostic requested by Diego: can open.spotify.com play FULL
// tracks inside an iOS WKWebView (the trick that worked for YouTube
// Music)? Full Spotify web playback needs EME DRM (FairPlay on Safari);
// this probe loads the site with the same desktop-Safari identity as the
// YTM site player, dumps the EME key-system matrix, then loads a Spotify
// embed page and tries to play, logging everything via ytDiag with the
// "probe:" prefix. Runs once per install (UserDefaults flag); delete this
// section once the question is settled.

@MainActor
final class SpotifyWebProbe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = SpotifyWebProbe()

    private var webView: WKWebView?
    private var navContinuation: CheckedContinuation<Bool, Never>?

    func runOnce() {
        let key = "PrimeDonut.SpotifyWebProbeDoneV2"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        Task { await self.run() }
    }

    private func run() async {
        ytDiag("YTDiag probe: start (spotify web player in WKWebView)")
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.userContentController.add(self, name: "pdProbe")
        let consoleScript = WKUserScript(
            source: """
            (function(){
              function send(level, args){
                try { window.webkit.messageHandlers.pdProbe.postMessage(level + ': ' + Array.prototype.map.call(args, function(a){ try { return typeof a === 'string' ? a : JSON.stringify(a); } catch(e){ return String(a); } }).join(' ')); } catch(e) {}
              }
              ['log','warn','error'].forEach(function(l){ var orig = console[l]; console[l] = function(){ send(l, arguments); if (orig) orig.apply(console, arguments); }; });
              window.addEventListener('error', function(e){ send('error', ['window.onerror: ' + e.message]); });
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(consoleScript)

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
        wv.navigationDelegate = self
        wv.isUserInteractionEnabled = false
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) ?? UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first {
            wv.frame = window.bounds
            wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.insertSubview(wv, at: 0)
            ytDiag("YTDiag probe: webview hosted")
        } else {
            ytDiag("YTDiag probe: NO WINDOW - capability checks only")
        }
        webView = wv

        // 1) Homepage + EME capability matrix.
        if await load("https://open.spotify.com/") {
            let js = """
            const out = { ua: navigator.userAgent, hasEME: !!navigator.requestMediaKeySystemAccess, hasMSE: !!window.MediaSource, title: document.title };
            const cfg = [{ initDataTypes: ['cenc', 'sinf'], audioCapabilities: [{ contentType: 'audio/mp4; codecs="mp4a.40.2"', robustness: '' }] }];
            for (const ks of ['com.apple.fps', 'com.apple.fps.1_0', 'com.apple.fps.2_0', 'com.apple.fps.3_0', 'org.widevine.alpha', 'com.microsoft.playready', 'org.w3.clearkey']) {
              try { await navigator.requestMediaKeySystemAccess(ks, cfg); out[ks] = 'OK'; }
              catch (e) { out[ks] = 'FAIL(' + e.name + ')'; }
            }
            return JSON.stringify(out);
            """
            if let result = await callJS(js) {
                ytDiag("YTDiag probe: EME matrix \(result)")
            } else {
                ytDiag("YTDiag probe: EME matrix JS failed")
            }
        } else {
            ytDiag("YTDiag probe: homepage load failed")
        }

        // 2) Embed page: try to play (30s preview when logged out; full
        // track only if logged in AND DRM works).
        if await load("https://open.spotify.com/embed/track/4cOdK2wGLETKBW3PvgPWqT") {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let snap = """
            const a = document.querySelector('audio');
            const btn = document.querySelector('[data-testid="play-button"], button[aria-label*="Play"], #play-button');
            return JSON.stringify({ title: document.title, hasAudio: !!a, src: a ? (a.currentSrc || a.src || '') : '', paused: a ? a.paused : null, btnFound: !!btn });
            """
            if let r = await callJS(snap) { ytDiag("YTDiag probe: embed snapshot \(r)") }
            let playJS = """
            const a = document.querySelector('audio');
            const btn = document.querySelector('[data-testid="play-button"], button[aria-label*="Play"], #play-button');
            let out = 'none';
            try { if (btn) { btn.click(); out = 'clicked-button'; } } catch (e) { out = 'btnErr ' + e.name; }
            if (a) { try { const p = a.play(); if (p) { p.then(function(){ out += ' audio.play resolved'; }).catch(function(e){ out += ' audio.play rejected ' + e.name; }); } } catch (e) { out += ' audio.play threw ' + e.name; } }
            return out;
            """
            if let r = await callJS(playJS) { ytDiag("YTDiag probe: embed play attempt \(r)") }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            let snap2 = """
            const a = document.querySelector('audio');
            return JSON.stringify({ hasAudio: !!a, t: a ? a.currentTime : null, d: a ? a.duration : null, paused: a ? a.paused : null, rs: a ? a.readyState : null, err: a && a.error ? a.error.code + '/' + a.error.message : '', src: a ? (a.currentSrc || '') : '' });
            """
            if let r = await callJS(snap2) { ytDiag("YTDiag probe: embed after-play \(r)") }
        } else {
            ytDiag("YTDiag probe: embed load failed")
        }

        ytDiag("YTDiag probe: done")
        wv.removeFromSuperview()
        wv.stopLoading()
        webView = nil
    }

    private func load(_ urlString: String) async -> Bool {
        guard let wv = webView, let url = URL(string: urlString) else { return false }
        let ok: Bool = await withCheckedContinuation { cont in
            navContinuation = cont
            wv.load(URLRequest(url: url))
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if let pending = self.navContinuation {
                    self.navContinuation = nil
                    pending.resume(returning: false)
                }
            }
        }
        ytDiag("YTDiag probe: loaded \(urlString) ok=\(ok)")
        return ok
    }

    private func callJS(_ js: String) async -> String? {
        guard let wv = webView else { return nil }
        do {
            let value = try await wv.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)
            if let value { return value as? String ?? String(describing: value) }
            return "null"
        } catch {
            return "JSERR \(error.localizedDescription)"
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let cont = navContinuation {
            navContinuation = nil
            cont.resume(returning: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        ytDiag("YTDiag probe: nav fail \((error as NSError).domain) \((error as NSError).code)")
        if let cont = navContinuation {
            navContinuation = nil
            cont.resume(returning: false)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        ytDiag("YTDiag probe: provisional fail \((error as NSError).domain) \((error as NSError).code)")
        if let cont = navContinuation {
            navContinuation = nil
            cont.resume(returning: false)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? String {
            let trimmed = body.count > 300 ? String(body.prefix(300)) + "..." : body
            ytDiag("YTDiag probe: console \(trimmed)")
        }
    }
}

#endif
