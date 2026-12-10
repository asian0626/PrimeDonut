import Foundation
import CoreText
import Observation

@Observable
@MainActor
public final class CustomFontManager {
    public private(set) var importedFontNames: [String] = []
    private let fontsDirectory: URL

    public init(fontsDirectory: URL? = nil) {
        if let fontsDirectory {
            self.fontsDirectory = fontsDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fontsDirectory = appSupport.appendingPathComponent("PrimeDonut/Fonts", isDirectory: true)
        }
        registerExistingFonts()
    }

    @discardableResult
    public func importFont(from sourceURL: URL) throws -> String? {
        try FileManager.default.createDirectory(at: fontsDirectory, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.lowercased()
        guard ["ttf", "otf", "ttc"].contains(ext) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let destination = fontsDirectory.appendingPathComponent(sourceURL.lastPathComponent)
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        return registerFont(at: destination)
    }

    private func registerExistingFonts() {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: fontsDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for url in urls where ["ttf", "otf", "ttc"].contains(url.pathExtension.lowercased()) {
            _ = registerFont(at: url)
        }
    }

    private func registerFont(at url: URL) -> String? {
        var errorRef: Unmanaged<CFError>?
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, &errorRef)
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let first = descriptors.first,
              let postScript = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String else {
            return nil
        }
        if !importedFontNames.contains(postScript) {
            importedFontNames.append(postScript)
        }
        return postScript
    }
}
