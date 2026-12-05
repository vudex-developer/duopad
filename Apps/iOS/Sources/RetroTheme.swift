import SwiftUI
import UIKit

/// The "Retro Console" theme: colours, fonts, and the map of the rendered
/// artwork in Resources/Retro.
///
/// The screens are photographs of a rendered device, not drawn shapes. Each
/// one is a clean "plate" image with everything that moves removed, plus
/// small sprites (keycaps, fader knob) and a layout file that says where the
/// moving parts go. tools/retro/build_assets.py makes all of it from the
/// design render.
enum Retro {
    static let body = Color(hex: "#EFE5D4")
    static let accent = Color(hex: "#EE5A20")
    static let ink = Color(hex: "#1C2614")
    static let legend = Color(hex: "#1B1A17")
    static let cream = Color(hex: "#F6EEDF")

    static func lcdFont(_ size: CGFloat) -> Font {
        // VT323 is bundled (SIL Open Font License). Glyphs it lacks, such as
        // Korean, fall back to the system face.
        .custom("VT323-Regular", fixedSize: size)
    }

    static func legendFont(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy)
    }

    static func image(_ name: String) -> UIImage {
        UIImage(named: name) ?? UIImage()
    }
}

/// Which rendered screen to show.
enum RetroScreenKind: String {
    case pocket, desk, full
}

struct RetroLayout: Decodable {
    let screens: [String: RetroScreen]

    static let shared: RetroLayout? = {
        guard let url = Bundle.main.url(forResource: "retro_layout", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(RetroLayout.self, from: data)
    }()

    static func screen(_ kind: RetroScreenKind) -> RetroScreen? {
        shared?.screens[kind.rawValue]
    }
}

/// Rects are [x, y, width, height] as fractions of the screen image.
/// Single lengths are fractions of its width.
struct RetroScreen: Decodable {
    struct Key: Decodable {
        let id: String
        /// The grid cell from gap to gap: where the cap sprite is drawn.
        let cell: [Double]
    }

    struct Fader: Decodable {
        let id: String
        let track: [Double]
        /// x of the knob centre at 0 and at 1.
        let travel: [Double]
        let centerY: Double
        let knob: [Double]
    }

    struct Dial: Decodable {
        let center: [Double]
        let radius: Double
        let pointerInner: Double
        let pointerOuter: Double
        let pointerWidth: Double
        /// Degrees, 0 is straight up, clockwise.
        let minAngle: Double
        let maxAngle: Double
    }

    struct Meter: Decodable {
        let hub: [Double]
        let length: Double
        let minAngle: Double
        let maxAngle: Double
    }

    let size: [Double]
    let grid: [Int]
    let keys: [Key]
    let lcds: [String: [Double]]
    let faders: [Fader]
    let linkText: [Double]
    let pageText: [Double]?
    let brand: [Double]?
    let dial: Dial?
    let vu: Meter?
    let led: [Double]
    let gapColor: String
    let chips: [[Double]]?

    var capacity: Int { keys.count }
}

/// Where the screen image sits inside the space it was given.
///
/// The image keeps its shape, apart from a stretch of up to 6% that lets it
/// reach the edges of a display whose shape is close but not the same.
struct RetroFit {
    let size: CGSize
    /// Points per pixel of the source image, for text and line sizes.
    let unit: CGFloat
    private let imageWidth: CGFloat

    init(screen: RetroScreen, in box: CGSize) {
        let imageW = CGFloat(screen.size[0]), imageH = CGFloat(screen.size[1])
        let aspect = imageW / imageH
        var w = box.width, h = box.height
        if box.width / max(box.height, 1) > aspect {
            w = min(box.width, h * aspect * 1.06)
        } else {
            h = min(box.height, w / aspect * 1.06)
        }
        size = CGSize(width: w, height: h)
        unit = min(w / imageW, h / imageH)
        imageWidth = imageW
    }

    func rect(_ r: [Double]) -> CGRect {
        guard r.count == 4 else { return .zero }
        return CGRect(x: r[0] * size.width, y: r[1] * size.height, width: r[2] * size.width, height: r[3] * size.height)
    }

    func point(_ p: [Double]) -> CGPoint {
        guard p.count == 2 else { return .zero }
        return CGPoint(x: p[0] * size.width, y: p[1] * size.height)
    }

    /// A length given as a fraction of the image width. It follows the
    /// smaller axis scale so that round things stay round.
    func length(_ fraction: Double) -> CGFloat {
        CGFloat(fraction) * unit * imageWidth
    }
}

extension View {
    /// Puts a layer on a rect of the screen image.
    func place(_ rect: CGRect) -> some View {
        frame(width: max(rect.width, 0), height: max(rect.height, 0))
            .position(x: rect.midX, y: rect.midY)
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x3A3A3C
        self.init(red: Double((value >> 16) & 0xff) / 255,
                  green: Double((value >> 8) & 0xff) / 255,
                  blue: Double(value & 0xff) / 255)
    }
}
