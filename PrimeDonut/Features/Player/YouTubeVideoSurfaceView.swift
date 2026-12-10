#if os(iOS)
import SwiftUI
import UIKit

struct YouTubeVideoSurfaceView: UIViewRepresentable {
    let engine: YouTubeWebPlayerEngine

    final class Coordinator {
        let engine: YouTubeWebPlayerEngine
        init(engine: YouTubeWebPlayerEngine) {
            self.engine = engine
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(engine: engine)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        engine.attachToVisibleSurface(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        engine.attachToVisibleSurface(uiView)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.engine.detachFromVisibleSurface(uiView)
    }
}
#endif
