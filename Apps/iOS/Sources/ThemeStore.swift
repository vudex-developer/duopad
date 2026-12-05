import SwiftUI
import UIKit
import DuoPadKit

/// The theme engine on the phone: which themes exist, which one is on, and
/// where its pictures and layout are.
///
/// A theme is a folder in the app, `Themes/<themeId>/`, with `theme.json`,
/// `layout.json` and the images. Adding a theme is adding a folder; no code
/// changes. Nothing here decides whether the user may use a theme. That is
/// the entitlement manager's job, before it calls `select`.
@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    static let storageKey = "activeThemeID"

    /// Every known theme in store order, including ones whose artwork is
    /// not in this build.
    @Published private(set) var registry: ThemeRegistry
    /// The theme on show. Always one of `installed`.
    @Published private(set) var active: ThemeManifest

    private var layouts: [String: RetroLayout] = [:]
    private let images = NSCache<NSString, UIImage>()

    var activeThemeID: String { active.themeId }

    /// Themes whose artwork is in this build, so they can be applied.
    var installed: [ThemeManifest] {
        registry.themes.filter { Self.folder(for: $0.themeId) != nil }
    }

    private init() {
        var registry = ThemeRegistry.catalogue
        for theme in registry.themes {
            if let folder = Self.folder(for: theme.themeId),
               let data = try? Data(contentsOf: folder.appendingPathComponent("theme.json")),
               let manifest = try? ThemeRegistry.decode(data), manifest.themeId == theme.themeId {
                registry.register(manifest)
            }
        }
        self.registry = registry
        let stored = UserDefaults.standard.string(forKey: Self.storageKey)
        let usable = stored.flatMap { id in Self.folder(for: id) != nil ? id : nil }
        active = registry.resolve(usable)
            ?? ThemeManifest(themeId: ThemeID.fallback, themeName: "Retro Original")
        images.countLimit = 40
    }

    /// Makes a theme the active one and remembers it. Does nothing for a
    /// theme that is unknown or has no artwork in this build.
    func select(_ themeID: String) {
        guard themeID != active.themeId, let theme = registry.theme(themeID),
              Self.folder(for: themeID) != nil else { return }
        // The outgoing theme's pictures are large; let them go.
        images.removeAllObjects()
        active = theme
        UserDefaults.standard.set(themeID, forKey: Self.storageKey)
        FeedbackEngine.shared.use(soundPack: theme.soundPack)
    }

    // MARK: Files

    /// The folder holding a theme's files, or nil when it is not in the app.
    static func folder(for themeID: String) -> URL? {
        guard let root = Bundle.main.resourceURL else { return nil }
        let folder = root.appendingPathComponent("Themes", isDirectory: true)
            .appendingPathComponent(themeID, isDirectory: true)
        let manifest = folder.appendingPathComponent("theme.json")
        return FileManager.default.fileExists(atPath: manifest.path) ? folder : nil
    }

    /// A picture of the active theme by its file name without ".png", for
    /// example "desk_plate".
    func image(_ name: String) -> UIImage {
        let key = "\(active.themeId)/\(name)" as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard let folder = Self.folder(for: active.themeId),
              let image = UIImage(contentsOfFile: folder.appendingPathComponent("\(name).png").path) else {
            return UIImage()
        }
        images.setObject(image, forKey: key)
        return image
    }

    /// Where the moving parts go on each screen of the active theme.
    var layout: RetroLayout? {
        if let cached = layouts[active.themeId] { return cached }
        guard let folder = Self.folder(for: active.themeId),
              let data = try? Data(contentsOf: folder.appendingPathComponent("\(active.assetManifest.layout).json"))
        else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let layout = try? decoder.decode(RetroLayout.self, from: data) else { return nil }
        layouts[active.themeId] = layout
        return layout
    }

    func colour(_ key: ThemePaletteKey) -> Color {
        Color(hex: active.colour(key))
    }
}
