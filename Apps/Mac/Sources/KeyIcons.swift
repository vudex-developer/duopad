import AppKit
import CryptoKit
import DuoPadKit

/// Pictures for keys the user set to open an app or a website: the app's
/// own icon as installed on this Mac, or the website's own icon fetched
/// from that site. Nothing is bundled. The phone gets PNGs named by a
/// content hash (PadKey.image), never the app or the address.
@MainActor
final class KeyIconProvider {
    /// Called when a website icon arrives, so the deck can be sent again.
    var onChange: (() -> Void)?
    /// Whether a key still opens this host. Checked before fetching, so a
    /// half-typed address is never looked up.
    var stillWanted: ((String) -> Bool)?

    /// Side of the PNG sent to the phone, in pixels.
    private static let side: CGFloat = 160

    private var pngByID: [String: Data] = [:]
    private var idByApp: [String: String] = [:]
    private var idByHost: [String: String] = [:]
    private var fetching: Set<String> = []

    /// The picture id for this action, if there is one yet. A website icon
    /// is fetched in the background the first time; until it arrives the
    /// key keeps its symbol.
    func imageID(for action: KeyAction) -> String? {
        switch action {
        case .launchApp(let bundleID):
            if let id = idByApp[bundleID] { return id }
            guard !bundleID.isEmpty,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
                  let png = Self.png(NSWorkspace.shared.icon(forFile: url.path)) else { return nil }
            let id = remember(png)
            idByApp[bundleID] = id
            return id
        case .openURL(let string):
            guard let url = URL(string: string), let host = url.host()?.lowercased(), host.contains("."),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            if let id = idByHost[host] { return id }
            if let png = Self.cached(host: host) {
                let id = remember(png)
                idByHost[host] = id
                return id
            }
            fetch(host: host)
            return nil
        default:
            return nil
        }
    }

    func png(for id: String) -> Data? { pngByID[id] }

    private func remember(_ png: Data) -> String {
        let id = SHA256.hash(data: png).prefix(8).map { String(format: "%02x", $0) }.joined()
        pngByID[id] = png
        return id
    }

    // MARK: Website icons

    private func fetch(host: String) {
        guard !fetching.contains(host) else { return }
        fetching.insert(host)
        Task {
            // Wait until the user has stopped typing the address.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard stillWanted?(host) ?? true else {
                fetching.remove(host)
                return
            }
            let data = await Self.download(host: host)
            fetching.remove(host)
            guard let data, let image = NSImage(data: data), let png = Self.png(image) else { return }
            Self.store(png, host: host)
            idByHost[host] = remember(png)
            onChange?()
        }
    }

    /// The site's touch icon, then an icon the page links to, then
    /// /favicon.ico. Only the site itself is asked.
    private nonisolated static func download(host: String) async -> Data? {
        let base = URL(string: "https://\(host)")!
        let session = URLSession(configuration: .ephemeral)
        var finalURL = base
        func get(_ url: URL, limit: Int = 1_000_000) async -> Data? {
            var request = URLRequest(url: url, timeoutInterval: 8)
            request.setValue("VU:DECK Companion", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, data.count < limit else { return nil }
            if let url = response.url { finalURL = url }
            return data
        }
        if let data = await get(base.appendingPathComponent("apple-touch-icon.png")), NSImage(data: data) != nil {
            return data
        }
        if let page = await get(base, limit: 3_000_000), let html = String(data: page, encoding: .utf8)
            ?? String(data: page, encoding: .isoLatin1),
           // Relative to where the page ended up after any redirect.
           let href = linkedIcon(in: html), let url = URL(string: href, relativeTo: finalURL),
           let data = await get(url.absoluteURL), NSImage(data: data) != nil {
            return data
        }
        if let data = await get(base.appendingPathComponent("favicon.ico")), NSImage(data: data) != nil {
            return data
        }
        return nil
    }

    /// The best `<link rel="…icon…" href="…">` on the page: an
    /// apple-touch-icon first, then the largest size given.
    nonisolated static func linkedIcon(in html: String) -> String? {
        guard let tag = try? NSRegularExpression(pattern: "<link\\b[^>]*>", options: [.caseInsensitive]) else { return nil }
        func attribute(_ name: String, _ text: String) -> String? {
            let pattern = "\\b\(name)\\s*=\\s*([\"'])(.*?)\\1"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 2), in: text) else { return nil }
            return String(text[range])
        }
        var best: (score: Int, href: String)?
        for match in tag.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range, in: html) else { continue }
            let text = String(html[range])
            guard let rel = attribute("rel", text)?.lowercased(), rel.contains("icon"),
                  let href = attribute("href", text), !href.hasPrefix("data:") else { continue }
            let size = attribute("sizes", text).flatMap { Int($0.lowercased().split(separator: "x").first ?? "") } ?? 16
            let score = (rel.contains("apple-touch-icon") ? 10_000 : 0) + size
            if best == nil || score > best!.score { best = (score, href) }
        }
        return best?.href
    }

    // MARK: Disk cache

    private static var folder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("app.duopad.mac/site-icons-160", isDirectory: true)
    }

    private static func cached(host: String) -> Data? {
        try? Data(contentsOf: folder.appendingPathComponent("\(host).png"))
    }

    private static func store(_ png: Data, host: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? png.write(to: folder.appendingPathComponent("\(host).png"))
    }

    // MARK: Drawing

    /// The image drawn into a square of `side` pixels and encoded as PNG.
    private static func png(_ image: NSImage) -> Data? {
        let px = Int(side)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
