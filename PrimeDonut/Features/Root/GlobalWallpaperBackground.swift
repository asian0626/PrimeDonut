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
                Color.black
                    .ignoresSafeArea()
            } else {
                Color(white: 0.96)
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
                        .overlay(Color.black.opacity(0.28))
                }
                #endif
            }
        }
    }
}
