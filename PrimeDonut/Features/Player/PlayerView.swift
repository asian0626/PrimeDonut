import SwiftUI
import CoreGraphics
import ImageIO

struct PlayerView: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss
    @Namespace private var coverNamespace

    @State private var showLyricsMode = false
    @State private var showVideoMode = false
    @State private var showLayoutEditor = false
    @State private var showLyricsSettings = false
    @State private var showSourceSwitcher = false
    @State private var showQueue = false
    @State private var palette: CoverPalette = .fallback
    @State private var dragVerticalOffset: CGFloat = 0

    // Transient drag-start & preview offsets so UserDefaults is written once on drag end
    @State private var dragStartTransform: ElementTransform?
    @State private var liveProgressTransform: ElementTransform?
    @State private var liveControlsTransform: ElementTransform?
    @State private var liveIndicatorTransform: ElementTransform?

    var body: some View {
        let state = deps.coordinator.state
        let layout = deps.configStore.playerLayout
        let theme = deps.configStore.theme
        let activeProgress = liveProgressTransform ?? layout.progressTransform
        let activeControls = liveControlsTransform ?? layout.controlsTransform
        let activeIndicator = liveIndicatorTransform ?? layout.indicatorTransform

        ZStack {
            LinearGradient(
                colors: [
                    palette.dominant.color,
                    palette.secondary.color.opacity(0.92),
                    Color.black.opacity(0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.65), value: palette)

            AmbiencePulseView(
                intensity: theme.ambiencePulseIntensity,
                isPlaying: state.isPlaying,
                primaryColor: palette.highlight.color,
                secondaryColor: palette.secondary.color
            )

            VStack(spacing: 16) {
                topBar(state: state)

                if showLyricsMode {
                    LyricsView(
                        lyrics: deps.coordinator.currentLyrics,
                        currentTime: state.currentTime,
                        palette: palette
                    ) { targetTime in
                        Task { await deps.coordinator.seek(to: targetTime) }
                    }
                } else {
                    Spacer(minLength: 8)
                    #if os(iOS)
                    if showVideoMode && state.activeEnginePlatform == .youtubeMusic {
                        YouTubeVideoSurfaceView(engine: deps.youtubeWebEngine)
                            .frame(width: 300, height: 210)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .stroke(.white.opacity(0.18), lineWidth: 1)
                            )
                            .shadow(color: palette.highlight.color.opacity(0.35), radius: 24, y: 12)
                    } else {
                        coverArtwork(state: state, theme: theme)
                    }
                    #else
                    coverArtwork(state: state, theme: theme)
                    #endif
                    Spacer(minLength: 8)
                }

                if let err = state.errorMessage, !err.isEmpty {
                    Text(resolvedErrorMessage(err))
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.red.opacity(0.45), in: Capsule())
                }

                ProgressBarStylesView(
                    style: theme.progressBarStyle,
                    currentTime: state.currentTime,
                    duration: state.duration,
                    accentColor: theme.resolvedAccentColor,
                    secondaryColor: palette.highlight.color
                ) { target in
                    Task { await deps.coordinator.seek(to: target) }
                }
                .padding(.horizontal, 24)
                .scaleEffect(activeProgress.scale)
                .offset(x: activeProgress.offsetX, y: activeProgress.offsetY)
                .gesture(
                    layoutDragGesture(target: .progress),
                    including: showLayoutEditor ? .all : .none
                )

                controlsRow(state: state, theme: theme)
                    .scaleEffect(activeControls.scale)
                    .offset(x: activeControls.offsetX, y: activeControls.offsetY)
                    .gesture(
                        layoutDragGesture(target: .controls),
                        including: showLayoutEditor ? .all : .none
                    )

                if layout.showBottomIndicator {
                    bottomActionIndicator(state: state)
                        .scaleEffect(activeIndicator.scale)
                        .offset(x: activeIndicator.offsetX, y: activeIndicator.offsetY)
                        .gesture(
                            layoutDragGesture(target: .indicator),
                            including: showLayoutEditor ? .all : .none
                        )
                }
            }
            .padding(.vertical, 12)
            .offset(y: dragVerticalOffset * 0.25)
            .gesture(
                trackSwipeGesture,
                including: (showLayoutEditor || showLyricsMode) ? .none : .all
            )

            if showLayoutEditor {
                VStack {
                    Spacer()
                    LayoutEditorOverlay(isPresented: $showLayoutEditor)
                        .padding(.bottom, 16)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showLyricsSettings) {
            LyricsSettingsSheet()
        }
        .sheet(isPresented: $showSourceSwitcher) {
            if let track = deps.coordinator.currentTrack {
                SourceSwitcherSheet(track: track)
            }
        }
        .sheet(isPresented: $showQueue) {
            QueueSheet()
        }
        .task(id: state.currentTrackID) {
            await refreshPalette(for: state)
        }
        .onChange(of: state.activeEnginePlatform) { _, newPlatform in
            if newPlatform != .youtubeMusic {
                showVideoMode = false
            }
        }
    }

    private func resolvedErrorMessage(_ raw: String) -> String {
        let localized = deps.l10n.localized(raw)
        return localized == raw ? raw : localized
    }

    private func topBar(state: PlaybackState) -> some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
            }
            .prismGlassButton()

            if showLyricsMode {
                artworkImage(urlString: state.artworkURLString, cornerRadius: 8)
                    .frame(width: 40, height: 40)
                    .matchedGeometryEffect(id: "albumCover", in: coverNamespace)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                            showLyricsMode = false
                        }
                    }
            }

            VStack(alignment: showLyricsMode ? .leading : .center, spacing: 2) {
                Text(state.currentTitle.isEmpty ? deps.l10n.localized("player.nothingPlaying") : state.currentTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(state.currentArtist)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: showLyricsMode ? .leading : .center)

            PrismGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    if state.activeEnginePlatform == .youtubeMusic {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                if showLyricsMode {
                                    showLyricsMode = false
                                    showVideoMode = true
                                } else {
                                    showVideoMode.toggle()
                                }
                            }
                        } label: {
                            Image(systemName: showVideoMode ? "photo" : "play.rectangle.fill")
                        }
                        .prismGlassButton()
                        .accessibilityLabel(deps.l10n.localized("player.videoMode.toggle"))
                    }

                    Button {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                            showLyricsMode.toggle()
                        }
                    } label: {
                        Image(systemName: "quote.bubble")
                    }
                    .prismGlassButton()

                    Menu {
                        if state.activeEnginePlatform == .youtubeMusic {
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                    showLyricsMode = false
                                    showVideoMode.toggle()
                                }
                            } label: {
                                Label(
                                    deps.l10n.localized("player.videoMode.toggle"),
                                    systemImage: showVideoMode ? "photo" : "play.rectangle.fill"
                                )
                            }
                        }
                        Button {
                            showSourceSwitcher = true
                        } label: {
                            Label(deps.l10n.localized("player.sourceSwitcher.title"), systemImage: "arrow.triangle.2.circlepath")
                        }
                        Button {
                            showLyricsSettings = true
                        } label: {
                            Label(deps.l10n.localized("lyrics.style.title"), systemImage: "textformat")
                        }
                        Button {
                            withAnimation { showLayoutEditor.toggle() }
                        } label: {
                            Label(deps.l10n.localized("player.layoutEditor.title"), systemImage: "slider.horizontal.3")
                        }
                        if state.activeCapabilities.contains(.variableSpeed) {
                            Menu(deps.l10n.localized("player.rate.title")) {
                                ForEach([Float(0.5), 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                                    Button(String(format: "%.2gx", rate)) {
                                        Task { await deps.coordinator.setRate(rate) }
                                    }
                                }
                            }
                        }
                        Menu(deps.l10n.localized("player.sleepTimer.title")) {
                            ForEach([15, 30, 45, 60], id: \.self) { mins in
                                Button("\(mins) min") {
                                    deps.coordinator.sleepTimer.start(minutes: mins) {
                                        if deps.coordinator.state.isPlaying {
                                            await deps.coordinator.togglePlayPause()
                                        }
                                    }
                                }
                            }
                            if deps.coordinator.sleepTimer.isActive {
                                Button(deps.l10n.localized("common.cancel"), role: .destructive) {
                                    deps.coordinator.sleepTimer.cancel()
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .prismGlassButton()
                }
            }
        }
        .padding(.horizontal)
    }

    private func coverArtwork(state: PlaybackState, theme: ThemeConfig) -> some View {
        let shape = theme.circularCoverMode
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

        return RotatingCoverWrapper(
            isRotating: state.isPlaying && theme.circularCoverMode && theme.rotateCircularCover
        ) {
            ZStack(alignment: .bottom) {
                artworkImage(urlString: state.artworkURLString, cornerRadius: theme.circularCoverMode ? 134 : 26)
                if let platform = state.activeEnginePlatform {
                    Text(platform.displayBadgeCode)
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.38), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(.bottom, 14)
                }
            }
            .frame(width: 268, height: 268)
            .clipShape(shape)
            .shadow(color: palette.highlight.color.opacity(0.35), radius: 24, y: 12)
        }
        .matchedGeometryEffect(id: "albumCover", in: coverNamespace)
        // Apple Music behaviour: artwork settles smaller while paused and
        // blooms to full size while playing.
        .scaleEffect(state.isPlaying ? 1 : 0.88)
        .animation(.spring(response: 0.55, dampingFraction: 0.82), value: state.isPlaying)
        .onTapGesture {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                showLyricsMode = true
            }
        }
    }

    @ViewBuilder
    private func artworkImage(urlString: String?, cornerRadius: CGFloat) -> some View {
        if let urlString, let url = URL(string: urlString), !url.isFileURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    coverPlaceholder(cornerRadius: cornerRadius)
                }
            }
        } else {
            coverPlaceholder(cornerRadius: cornerRadius)
        }
    }

    private func coverPlaceholder(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [palette.highlight.color.opacity(0.85), palette.dominant.color],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.white.opacity(0.92))
            }
    }

    private func controlsRow(state: PlaybackState, theme: ThemeConfig) -> some View {
        PrismGlassGroup(spacing: 16) {
            HStack(spacing: 18) {
                Button {
                    deps.coordinator.cycleLoopMode()
                } label: {
                    Image(systemName: loopIconName(state.loopMode))
                }
                .prismGlassButton()

                Button {
                    Task { await deps.coordinator.skip(by: -15) }
                } label: {
                    Image(systemName: "gobackward.15")
                }
                .prismGlassButton()

                Button {
                    Task { await deps.coordinator.previousTrack() }
                } label: {
                    Image(systemName: "backward.fill")
                }
                .prismGlassButton()

                Button {
                    Task { await deps.coordinator.togglePlayPause() }
                } label: {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .padding(6)
                        .contentTransition(.symbolEffect(.replace))
                }
                .prismGlassButton(prominent: true, tint: theme.resolvedAccentColor)

                Button {
                    Task { await deps.coordinator.nextTrack() }
                } label: {
                    Image(systemName: "forward.fill")
                }
                .prismGlassButton()

                Button {
                    Task { await deps.coordinator.skip(by: 15) }
                } label: {
                    Image(systemName: "goforward.15")
                }
                .prismGlassButton()
            }
        }
    }

    private func bottomActionIndicator(state: PlaybackState) -> some View {
        PrismGlassGroup(spacing: 12) {
            HStack(spacing: 14) {
                if let track = deps.coordinator.currentTrack {
                    Button {
                        Task { await deps.coordinator.toggleCurrentFavorite() }
                    } label: {
                        Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                            .foregroundStyle(track.isFavorite ? Color.red : Color.primary)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .prismGlassButton()
                }

                Button {
                    showSourceSwitcher = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform")
                        Text(state.activeEnginePlatform?.displayBadgeCode ?? "--")
                            .font(.caption.bold())
                    }
                }
                .prismGlassButton()

                Button {
                    showQueue = true
                } label: {
                    Image(systemName: "list.bullet")
                }
                .prismGlassButton()
            }
        }
        .padding(.bottom, 6)
    }

    private func loopIconName(_ mode: LoopMode) -> String {
        switch mode {
        case .sequential: return "repeat"
        case .repeatOne: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    private func layoutDragGesture(target: LayoutEditorOverlay.LayoutTarget) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let base: ElementTransform
                if let existing = dragStartTransform {
                    base = existing
                } else {
                    let current = currentTransform(for: target)
                    dragStartTransform = current
                    base = current
                }
                let updated = PlayerInteractionHelpers.accumulatedOffset(from: base, translation: value.translation)
                setLiveTransform(updated, for: target)
            }
            .onEnded { value in
                let base = dragStartTransform ?? currentTransform(for: target)
                let finalTransform = PlayerInteractionHelpers.accumulatedOffset(from: base, translation: value.translation)
                commitTransform(finalTransform, for: target)
                dragStartTransform = nil
                clearLiveTransform(for: target)
            }
    }

    private func currentTransform(for target: LayoutEditorOverlay.LayoutTarget) -> ElementTransform {
        switch target {
        case .progress: return deps.configStore.playerLayout.progressTransform
        case .controls: return deps.configStore.playerLayout.controlsTransform
        case .indicator: return deps.configStore.playerLayout.indicatorTransform
        }
    }

    private func setLiveTransform(_ value: ElementTransform, for target: LayoutEditorOverlay.LayoutTarget) {
        switch target {
        case .progress: liveProgressTransform = value
        case .controls: liveControlsTransform = value
        case .indicator: liveIndicatorTransform = value
        }
    }

    private func clearLiveTransform(for target: LayoutEditorOverlay.LayoutTarget) {
        switch target {
        case .progress: liveProgressTransform = nil
        case .controls: liveControlsTransform = nil
        case .indicator: liveIndicatorTransform = nil
        }
    }

    private func commitTransform(_ value: ElementTransform, for target: LayoutEditorOverlay.LayoutTarget) {
        switch target {
        case .progress: deps.configStore.playerLayout.progressTransform = value
        case .controls: deps.configStore.playerLayout.controlsTransform = value
        case .indicator: deps.configStore.playerLayout.indicatorTransform = value
        }
    }

    private var trackSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 36)
            .onChanged { value in
                if abs(value.translation.height) > abs(value.translation.width) {
                    dragVerticalOffset = value.translation.height
                }
            }
            .onEnded { value in
                dragVerticalOffset = 0
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx), abs(dy) > 70 {
                    Task {
                        if dy < 0 {
                            await deps.coordinator.nextTrack()
                        } else {
                            await deps.coordinator.previousTrack()
                        }
                    }
                } else if abs(dx) > 75 {
                    Task {
                        if dx < 0 {
                            await deps.coordinator.nextTrack()
                        } else {
                            await deps.coordinator.previousTrack()
                        }
                    }
                }
            }
    }

    private func refreshPalette(for state: PlaybackState) async {
        if let urlStr = state.artworkURLString,
           let url = URL(string: urlStr),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let source = CGImageSourceCreateWithData(data as CFData, nil),
           let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            let extracted = CoverPaletteExtractor.extract(from: cgImage)
            palette = extracted
            deps.currentCoverPalette = extracted
            return
        }

        let accent = deps.configStore.theme.resolvedAccentRGBA
        let derived = CoverPalette(
            dominant: ColorComponents(red: accent.red * 0.35, green: accent.green * 0.35, blue: accent.blue * 0.45),
            secondary: ColorComponents(red: accent.red * 0.22, green: accent.green * 0.24, blue: accent.blue * 0.35),
            highlight: ColorComponents(red: accent.red, green: accent.green, blue: accent.blue),
            prefersLightForeground: true
        )
        palette = derived
        deps.currentCoverPalette = derived
    }
}

private struct RotatingCoverWrapper<Content: View>: View {
    let isRotating: Bool
    @ViewBuilder let content: () -> Content
    @State private var baseAngle: Double = 0
    @State private var startedAt: Date = .now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isRotating)) { timeline in
            let elapsed = isRotating ? timeline.date.timeIntervalSince(startedAt) : 0
            let angle = (baseAngle + elapsed * 18.0).truncatingRemainder(dividingBy: 360)
            content()
                .rotationEffect(.degrees(angle))
        }
        .onChange(of: isRotating) { _, rotating in
            if rotating {
                startedAt = .now
            } else {
                baseAngle = (baseAngle + Date().timeIntervalSince(startedAt) * 18.0).truncatingRemainder(dividingBy: 360)
            }
        }
    }
}
