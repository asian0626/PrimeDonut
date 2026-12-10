import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct LyricsView: View {
    @Environment(AppDependencies.self) private var deps
    let lyrics: LyricsDocument?
    let currentTime: TimeInterval
    let palette: CoverPalette
    let onSeek: (TimeInterval) -> Void

    @State private var isMultiSelectMode = false
    @State private var selectedLineIDs: Set<UUID> = []

    var body: some View {
        let style = deps.configStore.lyricsStyle
        let lines = lyrics?.lines ?? []

        VStack(spacing: 8) {
            if isMultiSelectMode && !lines.isEmpty {
                HStack(spacing: 12) {
                    Button(deps.l10n.localized("common.selectAll")) {
                        selectedLineIDs = Set(lines.map(\.id))
                    }
                    .prismGlassButton()

                    Button(deps.l10n.localized("player.lyrics.copySelected")) {
                        let text = PlayerInteractionHelpers.formatSelectedLyrics(
                            lines: lines,
                            selectedIDs: selectedLineIDs,
                            includeTranslation: style.showTranslation
                        )
                        copyToPasteboard(text)
                        isMultiSelectMode = false
                        selectedLineIDs.removeAll()
                    }
                    .prismGlassButton(prominent: true, tint: deps.configStore.theme.resolvedAccentColor)

                    Spacer()
                    Button(deps.l10n.localized("common.cancel")) {
                        isMultiSelectMode = false
                        selectedLineIDs.removeAll()
                    }
                    .prismGlassButton()
                }
                .padding(.horizontal)
            }

            if lines.isEmpty {
                Spacer()
                Text(deps.l10n.localized("lyrics.empty"))
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding()
                Spacer()
            } else {
                let activeIndex = LRCParser.activeLineIndex(in: lines, at: currentTime)
                GeometryReader { proxy in
                    ScrollViewReader { scrollProxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(
                                alignment: style.alignment == .center ? .center : .leading,
                                spacing: style.lineSpacing
                            ) {
                                Spacer(minLength: proxy.size.height * style.verticalGravity * 0.5)

                                ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                                    let isActive = index == activeIndex
                                    let distance = abs(index - (activeIndex ?? 0))
                                    let blur = isMultiSelectMode ? 0 : PlayerInteractionHelpers.blurRadius(
                                        lineDistance: distance,
                                        startDistance: style.blurStartDistance,
                                        strength: style.blurStrength
                                    )
                                    lyricRow(
                                        line: line,
                                        isActive: isActive,
                                        style: style,
                                        blur: blur
                                    )
                                    .id(line.id)
                                    .onTapGesture {
                                        if isMultiSelectMode {
                                            if selectedLineIDs.contains(line.id) {
                                                selectedLineIDs.remove(line.id)
                                            } else {
                                                selectedLineIDs.insert(line.id)
                                            }
                                        } else {
                                            onSeek(line.time)
                                        }
                                    }
                                    .onLongPressGesture {
                                        isMultiSelectMode = true
                                        selectedLineIDs.insert(line.id)
                                    }
                                }

                                Spacer(minLength: proxy.size.height * 0.45)
                            }
                            .padding(.horizontal, 24)
                            .offset(x: style.horizontalOffset)
                        }
                        .onChange(of: activeIndex) { _, newIdx in
                            guard !isMultiSelectMode, let newIdx, lines.indices.contains(newIdx) else { return }
                            withAnimation(.easeInOut(duration: 0.35)) {
                                scrollProxy.scrollTo(lines[newIdx].id, anchor: UnitPoint(x: 0.5, y: style.verticalGravity))
                            }
                        }
                    }
                }
                .rotation3DEffect(.degrees(style.pitchDegrees), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(style.yawDegrees), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            }
        }
    }

    @ViewBuilder
    private func lyricRow(
        line: LyricLine,
        isActive: Bool,
        style: LyricsStyleConfig,
        blur: Double
    ) -> some View {
        let activeColor = style.keepCustomColors ? style.activeLineColor.color : .white
        let inactiveColor = style.keepCustomColors ? style.inactiveLineColor.color : .white.opacity(0.45)
        let glowColor = style.keepCustomColors ? style.glowColor.color : palette.highlight.color

        HStack(spacing: 10) {
            if isMultiSelectMode {
                Image(systemName: selectedLineIDs.contains(line.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
            }

            VStack(alignment: style.alignment == .center ? .center : .leading, spacing: 6) {
                Text(line.text)
                    .font(lyricFont(size: style.fontSize, isActive: isActive))
                    .foregroundStyle(activeTextStyle(isActive: isActive, activeColor: activeColor, inactiveColor: inactiveColor, style: style))
                    .shadow(color: isActive ? glowColor.opacity(style.glowIntensity) : .clear, radius: isActive ? 12 * style.glowIntensity : 0)

                if style.showTranslation, let trans = line.translation, !trans.isEmpty {
                    Text(trans)
                        .font(.system(size: max(12, style.fontSize * 0.62), weight: .medium))
                        .foregroundStyle(isActive ? activeColor.opacity(0.88) : inactiveColor.opacity(0.75))
                }
            }
            .frame(maxWidth: .infinity, alignment: style.alignment == .center ? .center : .leading)
            .multilineTextAlignment(style.alignment == .center ? .center : .leading)
        }
        .scaleEffect(isActive ? style.activeScale : 1.0)
        .blur(radius: blur)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: isActive)
    }

    private func lyricFont(size: Double, isActive: Bool) -> Font {
        if let fontName = deps.configStore.theme.customFontPostScriptName {
            return .custom(fontName, size: size)
        }
        return .system(size: size, weight: isActive ? .bold : .semibold, design: .rounded)
    }

    private func activeTextStyle(
        isActive: Bool,
        activeColor: Color,
        inactiveColor: Color,
        style: LyricsStyleConfig
    ) -> AnyShapeStyle {
        guard isActive else { return AnyShapeStyle(inactiveColor) }
        switch style.gradientPreset {
        case .none:
            return AnyShapeStyle(activeColor)
        case .sunset:
            return AnyShapeStyle(LinearGradient(colors: [.yellow, .orange, .pink], startPoint: .leading, endPoint: .trailing))
        case .ocean:
            return AnyShapeStyle(LinearGradient(colors: [.cyan, .blue, .mint], startPoint: .leading, endPoint: .trailing))
        case .neon:
            return AnyShapeStyle(LinearGradient(colors: [.green, .cyan, .purple], startPoint: .leading, endPoint: .trailing))
        case .custom:
            return AnyShapeStyle(LinearGradient(colors: [style.gradientStartColor.color, style.gradientEndColor.color], startPoint: .leading, endPoint: .trailing))
        }
    }

    private func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }
}
