import Foundation
import CoreText

enum AppFontRegistry {
    static let familyName = "LXGW WenKai Light"

    @discardableResult
    static func registerBundledFonts() -> Bool {
        var urls: [URL] = []

        for directory in fontDirectories() {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ) else { continue }
            urls.append(contentsOf: files.filter {
                ["ttf", "otf"].contains($0.pathExtension.lowercased())
            })
        }

        var registeredAny = false
        for url in Array(Set(urls)) {
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                registeredAny = true
            }
        }
        return registeredAny
    }

    private static func fontDirectories() -> [URL] {
        var directories: [URL] = []
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appendingPathComponent("Fonts", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.path) {
                directories.append(bundled)
            }
        }
        return directories
    }
}
