import Foundation

public struct ElementTransform: Codable, Equatable, Sendable {
    public var offsetX: Double
    public var offsetY: Double
    public var scale: Double

    public init(offsetX: Double = 0, offsetY: Double = 0, scale: Double = 1.0) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.scale = scale
    }

    public func clamped() -> ElementTransform {
        ElementTransform(
            offsetX: min(max(offsetX, -160), 160),
            offsetY: min(max(offsetY, -160), 160),
            scale: min(max(scale, 0.6), 1.5)
        )
    }
}

public struct PlayerLayoutConfig: Codable, Equatable, Sendable {
    public var progressTransform: ElementTransform
    public var controlsTransform: ElementTransform
    public var indicatorTransform: ElementTransform
    public var showBottomIndicator: Bool

    public init(
        progressTransform: ElementTransform = ElementTransform(),
        controlsTransform: ElementTransform = ElementTransform(),
        indicatorTransform: ElementTransform = ElementTransform(),
        showBottomIndicator: Bool = true
    ) {
        self.progressTransform = progressTransform
        self.controlsTransform = controlsTransform
        self.indicatorTransform = indicatorTransform
        self.showBottomIndicator = showBottomIndicator
    }

    public func clamped() -> PlayerLayoutConfig {
        PlayerLayoutConfig(
            progressTransform: progressTransform.clamped(),
            controlsTransform: controlsTransform.clamped(),
            indicatorTransform: indicatorTransform.clamped(),
            showBottomIndicator: showBottomIndicator
        )
    }
}
