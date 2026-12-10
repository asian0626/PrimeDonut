import SwiftUI
import PhotosUI
#if canImport(UIKit)
import UIKit
#endif

struct WallpaperLibraryView: View {
    @Environment(AppDependencies.self) private var deps
    @State private var wallpapers: [WallpaperSnapshot] = []
    @State private var selectedSlot: WallpaperAppearanceSlot = .both
    @State private var pickedItem: PhotosPickerItem?

    var body: some View {
        @Bindable var config = deps.configStore

        List {
            Section {
                Toggle(deps.l10n.localized("settings.wallpaper.globalSync"), isOn: $config.theme.globalWallpaperSync)
                Toggle(deps.l10n.localized("settings.wallpaper.customBgColor"), isOn: $config.theme.useCustomBackgroundColor)
                if config.theme.useCustomBackgroundColor {
                    ColorPicker(deps.l10n.localized("settings.wallpaper.customBgColor"), selection: Binding(
                        get: { config.theme.customBackgroundColor.color },
                        set: { newColor in
                            config.theme.customBackgroundColor = RGBAColor(swiftUIColor: newColor)
                        }
                    ))
                }
            }

            Section {
                Picker(deps.l10n.localized("settings.wallpaper.slot"), selection: $selectedSlot) {
                    Text(deps.l10n.localized("settings.wallpaper.slotBoth")).tag(WallpaperAppearanceSlot.both)
                    Text(deps.l10n.localized("settings.wallpaper.slotLight")).tag(WallpaperAppearanceSlot.light)
                    Text(deps.l10n.localized("settings.wallpaper.slotDark")).tag(WallpaperAppearanceSlot.dark)
                }

                let addPhotoTitle = deps.l10n.localized("settings.wallpaper.addPhoto")
                PhotosPicker(selection: $pickedItem, matching: .images) {
                    Label(addPhotoTitle, systemImage: "photo.badge.plus")
                }
            }

            Section {
                ForEach(wallpapers) { wp in
                    HStack {
                        #if canImport(UIKit)
                        if let img = UIImage(contentsOfFile: wp.fileURL.path) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        #endif
                        VStack(alignment: .leading) {
                            Text(wp.fileName)
                                .font(.caption)
                                .lineLimit(1)
                            Text(wp.appearanceSlot.rawValue)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if wp.isActive {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(deps.configStore.theme.resolvedAccentColor)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Task {
                            try? await deps.wallpaperService.activateWallpaper(id: wp.id)
                            await reload()
                        }
                    }
                    .swipeActions {
                        Button(deps.l10n.localized("common.delete"), role: .destructive) {
                            Task {
                                try? await deps.wallpaperService.deleteWallpaper(id: wp.id)
                                await reload()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(deps.l10n.localized("settings.wallpaper.title"))
        .task {
            await reload()
        }
        .onChange(of: pickedItem) { _, newValue in
            guard let newValue else { return }
            Task {
                if let data = try? await newValue.loadTransferable(type: Data.self) {
                    _ = try? await deps.wallpaperService.saveWallpaper(imageData: data, slot: selectedSlot, activate: true)
                    await reload()
                }
                pickedItem = nil
            }
        }
    }

    private func reload() async {
        wallpapers = (try? await deps.wallpaperService.fetchAllWallpapers()) ?? []
        await deps.refreshActiveWallpaper()
    }
}
