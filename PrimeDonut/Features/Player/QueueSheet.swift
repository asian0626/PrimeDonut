import SwiftUI

struct QueueSheet: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(deps.coordinator.queue.enumerated()), id: \.element.id) { index, track in
                    Button {
                        Task {
                            await deps.coordinator.play(track: track, inQueue: deps.coordinator.queue)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.body.weight(deps.coordinator.currentIndex == index ? .bold : .regular))
                                    .foregroundStyle(deps.coordinator.currentIndex == index ? deps.configStore.theme.resolvedAccentColor : .primary)
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(track.primarySource.displayBadgeCode)
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(deps.l10n.localized("common.delete"), role: .destructive) {
                            deps.coordinator.removeFromQueue(at: index)
                        }
                    }
                }
            }
            .navigationTitle(deps.l10n.localized("player.queue.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(deps.l10n.localized("player.queue.clear")) {
                        deps.coordinator.clearQueue()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(deps.l10n.localized("common.done")) {
                        dismiss()
                    }
                }
            }
        }
    }
}
