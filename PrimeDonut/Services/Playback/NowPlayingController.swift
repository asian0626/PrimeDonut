import Foundation
import MediaPlayer
#if canImport(UIKit)
import UIKit
#endif

public protocol NowPlayingControlling: Sendable {
    func updateNowPlaying(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        elapsed: TimeInterval,
        rate: Float,
        isPlaying: Bool,
        artworkURL: URL?
    )
    func relinquishOwnership()
}

public final class NowPlayingController: NowPlayingControlling, @unchecked Sendable {
    private let onPlay: (@MainActor @Sendable () async -> Void)?
    private let onPause: (@MainActor @Sendable () async -> Void)?
    private let onNext: (@MainActor @Sendable () async -> Void)?
    private let onPrevious: (@MainActor @Sendable () async -> Void)?
    private let onSeek: (@MainActor @Sendable (TimeInterval) async -> Void)?
    private var commandsInstalled = false
    public private(set) var isCommandCenterOwned = false

    public init(
        onPlay: (@MainActor @Sendable () async -> Void)? = nil,
        onPause: (@MainActor @Sendable () async -> Void)? = nil,
        onNext: (@MainActor @Sendable () async -> Void)? = nil,
        onPrevious: (@MainActor @Sendable () async -> Void)? = nil,
        onSeek: (@MainActor @Sendable (TimeInterval) async -> Void)? = nil
    ) {
        self.onPlay = onPlay
        self.onPause = onPause
        self.onNext = onNext
        self.onPrevious = onPrevious
        self.onSeek = onSeek
    }

    public func updateNowPlaying(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        elapsed: TimeInterval,
        rate: Float,
        isPlaying: Bool,
        artworkURL: URL?
    ) {
        ensureRemoteCommandsInstalled()
        setRemoteCommandsEnabled(true)
        isCommandCenterOwned = true
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0.0
        ]

        #if canImport(UIKit)
        if let artworkURL, artworkURL.isFileURL, let image = UIImage(contentsOfFile: artworkURL.path) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        #endif

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    public func relinquishOwnership() {
        isCommandCenterOwned = false
        setRemoteCommandsEnabled(false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func setRemoteCommandsEnabled(_ enabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = enabled
        center.pauseCommand.isEnabled = enabled
        center.nextTrackCommand.isEnabled = enabled
        center.previousTrackCommand.isEnabled = enabled
        center.changePlaybackPositionCommand.isEnabled = enabled
    }

    private func ensureRemoteCommandsInstalled() {
        guard !commandsInstalled else { return }
        commandsInstalled = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            let cb = self?.onPlay
            Task { @MainActor in await cb?() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            let cb = self?.onPause
            Task { @MainActor in await cb?() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            let cb = self?.onNext
            Task { @MainActor in await cb?() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            let cb = self?.onPrevious
            Task { @MainActor in await cb?() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let cb = self?.onSeek
            let target = posEvent.positionTime
            Task { @MainActor in await cb?(target) }
            return .success
        }
    }
}
