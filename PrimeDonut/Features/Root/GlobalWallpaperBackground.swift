import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct GlobalWallpaperBackground: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if deps.configStore.theme.useCustomBackgroundColor {
                deps.configStore.theme.customBackgroundColor.color
                    .ignoresSafeArea()
            } else if colorScheme == .dark {
                // Deep, slightly blue-black gradient instead of flat pure
                // black: gives the material cards something to sit on and
                // reads as native depth rather than a void.
                LinearGradient(
                    colors: [
                        Color(red: 0.055, green: 0.055, blue: 0.075),
                        Color.black
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.985, green: 0.985, blue: 0.995),
                        Color(red: 0.935, green: 0.935, blue: 0.955)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }

            if deps.configStore.theme.globalWallpaperSync,
               let url = deps.resolvedWallpaperURL(isDarkMode: colorScheme == .dark) {
                #if canImport(UIKit)
                if let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                        .overlay(
                            // Gradient scrim: lighter at the top so the
                            // wallpaper shows, deeper at the bottom where
                            // text and the mini player live.
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(colorScheme == .dark ? 0.18 : 0.06),
                                    Color.black.opacity(colorScheme == .dark ? 0.48 : 0.22)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .ignoresSafeArea()
                        )
                }
                #endif
            }
        }
    }
}
