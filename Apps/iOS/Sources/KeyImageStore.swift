import UIKit
import SwiftUI

/// Key pictures from the Mac (the icon of the app a key opens, or the
/// website's own icon), by the id in PadKey.image. Kept on disk so a key
/// shows its picture straight away on the next launch.
@MainActor
final class KeyImageStore: ObservableObject {
    static let shared = KeyImageStore()

    @Published private(set) var images: [String: UIImage] = [:]

    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("key-images", isDirectory: true)
    }

    func image(_ id: String?) -> UIImage? {
        guard let id else { return nil }
        if let image = images[id] { return image }
        // Read from disk lazily, outside a view update.
        guard let data = try? Data(contentsOf: Self.folder.appendingPathComponent("\(id).png")),
              let image = UIImage(data: data) else { return nil }
        DispatchQueue.main.async { [weak self] in self?.images[id] = image }
        return image
    }

    func store(_ pngs: [String: Data]) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var next = images
        for (id, data) in pngs {
            guard id.allSatisfy({ $0.isHexDigit }), let image = UIImage(data: data) else { continue }
            try? data.write(to: Self.folder.appendingPathComponent("\(id).png"))
            next[id] = image
        }
        images = next
    }
}
