import SwiftUI

public extension View {
    @ViewBuilder
    func prismGlassButton(prominent: Bool = false, tint: Color? = nil) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            if prominent {
                if let tint {
                    self.buttonStyle(.glassProminent)
                        .tint(tint)
                        .buttonBorderShape(.capsule)
                } else {
                    self.buttonStyle(.glassProminent)
                        .buttonBorderShape(.capsule)
                }
            } else {
                self.buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            }
        } else {
            fallbackButtonStyle(prominent: prominent, tint: tint)
        }
        #else
        fallbackButtonStyle(prominent: prominent, tint: tint)
        #endif
    }

    @ViewBuilder
    private func fallbackButtonStyle(prominent: Bool, tint: Color?) -> some View {
        if prominent {
            self.buttonStyle(.borderedProminent)
                .tint(tint)
                .buttonBorderShape(.capsule)
        } else {
            self.buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
    }

    @ViewBuilder
    func prismGlassSurface<S: Shape>(in shape: S) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }

    @ViewBuilder
    func prismTabBottomAccessory<BarContent: View>(@ViewBuilder content: () -> BarContent) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self.tabViewBottomAccessory {
                content()
            }
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func prismPre26MiniPlayerInset<BarContent: View>(@ViewBuilder content: () -> BarContent) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self
        } else {
            self.safeAreaInset(edge: .bottom) {
                content()
            }
        }
        #else
        self.safeAreaInset(edge: .bottom) {
            content()
        }
        #endif
    }

    @ViewBuilder
    func prismCardSurface(_ style: UISurfaceStyle, cornerRadius: CGFloat = 18) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch style {
        case .softDefault:
            self.background(.ultraThinMaterial, in: shape)
        case .crystalClear:
            self.background(Color.white.opacity(0.08), in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 0.75))
        case .compactLight:
            self.background(.thinMaterial, in: shape)
        case .outlinedHighlight:
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.accentColor.opacity(0.45), lineWidth: 1.2))
        }
    }
}

public struct PrismGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    @ViewBuilder private let content: () -> Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

public extension ToolbarContent {
    @ToolbarContentBuilder
    func prismHideSharedGlassBackground() -> some ToolbarContent {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
