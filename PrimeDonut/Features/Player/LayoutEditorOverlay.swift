import SwiftUI

struct LayoutEditorOverlay: View {
    @Environment(AppDependencies.self) private var deps
    @Binding var isPresented: Bool
    @State private var selectedTarget: LayoutTarget = .controls

    enum LayoutTarget: String, CaseIterable, Identifiable {
        case progress
        case controls
        case indicator
        var id: String { rawValue }
    }

    var body: some View {
        @Bindable var config = deps.configStore
        VStack(spacing: 12) {
            HStack {
                Text(deps.l10n.localized("player.layoutEditor.title"))
                    .font(.headline)
                Spacer()
                Button(deps.l10n.localized("common.reset")) {
                    deps.configStore.resetLayoutToDefault()
                }
                .font(.caption.weight(.semibold))
                Button(deps.l10n.localized("common.done")) {
                    isPresented = false
                }
                .font(.caption.weight(.bold))
            }

            Picker("", selection: $selectedTarget) {
                Text(deps.l10n.localized("player.layoutEditor.progress")).tag(LayoutTarget.progress)
                Text(deps.l10n.localized("player.layoutEditor.controls")).tag(LayoutTarget.controls)
                Text(deps.l10n.localized("player.layoutEditor.indicator")).tag(LayoutTarget.indicator)
            }
            .pickerStyle(.segmented)

            let binding = transformBinding(for: selectedTarget, in: $config.playerLayout)

            HStack {
                Text("X: \(Int(binding.wrappedValue.offsetX))")
                    .font(.caption2.monospacedDigit())
                    .frame(width: 56, alignment: .leading)
                Slider(value: binding.offsetX, in: -160...160, step: 1)
            }
            HStack {
                Text("Y: \(Int(binding.wrappedValue.offsetY))")
                    .font(.caption2.monospacedDigit())
                    .frame(width: 56, alignment: .leading)
                Slider(value: binding.offsetY, in: -160...160, step: 1)
            }
            HStack {
                Text("Scale: \(String(format: "%.2fx", binding.wrappedValue.scale))")
                    .font(.caption2.monospacedDigit())
                    .frame(width: 72, alignment: .leading)
                Slider(value: binding.scale, in: 0.6...1.5, step: 0.05)
            }

            Toggle(deps.l10n.localized("player.layoutEditor.showIndicator"), isOn: $config.playerLayout.showBottomIndicator)
                .font(.caption)
        }
        .padding(16)
        .prismGlassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func transformBinding(
        for target: LayoutTarget,
        in layout: Binding<PlayerLayoutConfig>
    ) -> Binding<ElementTransform> {
        switch target {
        case .progress: return layout.progressTransform
        case .controls: return layout.controlsTransform
        case .indicator: return layout.indicatorTransform
        }
    }
}
