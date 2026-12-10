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
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
                    )
                    .padding(.horizontal, 24)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            PrismGlassGroup(spacing: 10) {
                HStack(spacing: 12) {
                    BeansCoverImage(
                        urlString: state.artworkURLString,
                        fallbackCode: state.activeEnginePlatform?.displayBadgeCode ?? "PD",
                        size: 40,
                        cornerRadius: 9
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.currentTitle.isEmpty ? deps.l10n.localized("player.nothingPlaying") : state.currentTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(state.currentArtist.isEmpty ? deps.l10n.localized("app.name") : state.currentArtist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTapOpenPlayer)

                    Spacer()

                    HStack(spacing: 16) {
                        Button {
                            Task { await deps.coordinator.previousTrack() }
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await deps.coordinator.togglePlayPause() }
                        } label: {
                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await deps.coordinator.nextTrack() }
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.88), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.11), lineWidth: 0.75))
                .padding(.horizontal, 12)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: activeToast)
    }
}
