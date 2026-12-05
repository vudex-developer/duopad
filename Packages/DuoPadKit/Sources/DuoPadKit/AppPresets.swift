import Foundation

/// Ready-made keys for well-known apps, offered in the Mac key editor.
///
/// Only the app's name and a generic SF Symbol go on the keycap, in a
/// neutral colour: no third-party logos are bundled. The editor lists an
/// app only when it is installed on the Mac; web presets are always listed.
public struct AppPreset: Hashable, Sendable, Identifiable {
    public let title: String
    public let symbol: String
    public let action: KeyAction
    /// Other bundle IDs the same app has shipped under, tried in order
    /// when the first is not installed.
    public var alternates: [String] = []

    public var id: String { title }

    /// The app to look for on the Mac, or nil for a web page.
    public var bundleID: String? {
        if case .launchApp(let id) = action { return id }
        return nil
    }

    public static let neutralTint = "#3A3A3C"

    public func key(id: String = UUID().uuidString) -> PadKey {
        PadKey(id: id, title: title, symbol: symbol, tint: Self.neutralTint)
    }
}

public struct AppPresetGroup: Hashable, Sendable, Identifiable {
    public let name: String
    public let presets: [AppPreset]
    public var id: String { name }
}

public enum AppPresets {
    private static func app(_ title: String, _ symbol: String, _ bundleIDs: String...) -> AppPreset {
        AppPreset(title: title, symbol: symbol, action: .launchApp(bundleID: bundleIDs[0]),
                  alternates: Array(bundleIDs.dropFirst()))
    }

    public static let groups: [AppPresetGroup] = [
        AppPresetGroup(name: "AI", presets: [
            // The current ChatGPT app is com.openai.codex; the older one,
            // now "ChatGPT (Classic)", is com.openai.chat.
            app("ChatGPT", "text.bubble", "com.openai.codex", "com.openai.chat"),
            app("Claude", "sparkles", "com.anthropic.claudefordesktop"),
        ]),
        AppPresetGroup(name: "Music", presets: [
            app("Spotify", "music.note.list", "com.spotify.client"),
            app("Music", "music.note", "com.apple.Music"),
        ]),
        AppPresetGroup(name: "Communication", presets: [
            AppPreset(title: "Gmail", symbol: "envelope", action: .openURL("https://mail.google.com")),
            app("Slack", "number", "com.tinyspeck.slackmacgap"),
            app("Discord", "bubble.left.and.bubble.right", "com.hnc.Discord"),
            app("Zoom", "video", "us.zoom.xos"),
        ]),
        AppPresetGroup(name: "Design", presets: [
            app("Figma", "pencil.and.ruler", "com.figma.Desktop"),
            app("Blender", "cube", "org.blenderfoundation.blender"),
            app("Photoshop", "photo", "com.adobe.Photoshop"),
        ]),
        AppPresetGroup(name: "Development", presets: [
            app("VS Code", "chevron.left.forwardslash.chevron.right", "com.microsoft.VSCode"),
            app("Xcode", "hammer", "com.apple.dt.Xcode"),
            app("Terminal", "terminal", "com.apple.Terminal"),
        ]),
        AppPresetGroup(name: "Documents", presets: [
            app("Notion", "doc.text", "notion.id"),
        ]),
    ]

    /// The groups with only the presets that can run here. `isInstalled`
    /// answers for a bundle ID; web presets always stay.
    public static func available(isInstalled: (String) -> Bool) -> [AppPresetGroup] {
        groups.compactMap { group in
            let presets = group.presets.compactMap { preset -> AppPreset? in
                guard let first = preset.bundleID else { return preset }
                guard let id = ([first] + preset.alternates).first(where: isInstalled) else { return nil }
                return AppPreset(title: preset.title, symbol: preset.symbol, action: .launchApp(bundleID: id))
            }
            return presets.isEmpty ? nil : AppPresetGroup(name: group.name, presets: presets)
        }
    }
}
