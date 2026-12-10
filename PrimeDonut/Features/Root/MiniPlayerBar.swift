import SwiftUI

struct MiniPlayerBar: View {
    @Environment(AppDependencies.self) private var deps
    let onTapOpenPlayer: () -> Void

    var body: some View {
        let state = deps.coordinator.state
        let activeToast = deps.toastMessage ?? state.errorMessage

        VStack(spacing: 8) {
            if let activeToast, !activeToast.isEmpty {
                Text(activeToast)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.20), radius: 16, y: 6)
                    .padding(.horizontal, 24)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            PrismGlassGroup(spacing: 10) {
                HStack(spacing: 12) {
                    BeansCoverImage(
                        urlString: state.artworkURLString,
                        fallbackCode: state.activeEnginePlatform?.displayBadgeCode ?? "PD",
                        size: 44,
                        cornerRadius: 10
                    )
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.currentTitle.isEmpty ? deps.l10n.localized("player.nothingPlaying") : state.currentTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(state.currentArtist.isEmpty ? deps.l10n.localized("app.name") : state.currentArtist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTapOpenPlayer)

                    Spacer()

                    HStack(spacing: 4) {
                        Button {
                            Task { await deps.coordinator.previousTrack() }
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 38, height: 38)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await deps.coordinator.togglePlayPause() }
                        } label: {
                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 42, height: 38)
                                .contentShape(Rectangle())
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await deps.coordinator.nextTrack() }
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 38, height: 38)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background {
                    // Frosted capsule with a progress hairline along its
                    // lower edge, Apple Music style.
                    GeometryReader { geo in
                        ZStack(alignment: .bottomLeading) {
                            Capsule()
                                .fill(.regularMaterial)
                            if state.duration > 0 {
                                Capsule()
                                    .fill(deps.configStore.theme.resolvedAccentColor.opacity(0.85))
                                    .frame(
                                        width: max(10, progressFraction(state) * (geo.size.width - 44)),
                                        height: 2.5
                                    )
                                    .padding(.horizontal, 22)
                                    .padding(.bottom, 1.5)
                                    .animation(.linear(duration: 0.5), value: state.currentTime)
                            }
                        }
                    }
                }
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.28), radius: 20, y: 8)
                .padding(.horizontal, 12)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: activeToast)
        .animation(.snappy(duration: 0.25), value: state.isPlaying)
    }

    private func progressFraction(_ state: PlaybackState) -> CGFloat {
        guard state.duration > 0 else { return 0 }
        return min(max(state.currentTime / state.duration, 0), 1)
    }
}
