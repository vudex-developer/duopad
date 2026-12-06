import SwiftUI
import UIKit
import DuoPadKit

/// The look of the active theme: colours, fonts, pictures and the map of
/// the rendered artwork.
///
/// The name is from when Retro was the only theme. It now reads whatever
/// theme `ThemeStore` has active, so views keep calling `Retro.ink` or
/// `Retro.image("desk_plate")` and get the right thing for any theme.
///
/// The screens are photographs of a rendered device, not drawn shapes. Each
/// one is a clean "plate" image with everything that moves removed, plus
/// small sprites (keycaps, fader knob) and a layout file that says where the
/// moving parts go. tools/retro/build_assets.py makes the Retro set from the
/// design render.
///
/// Call these on the main thread, as every view does.
enum Retro {
    static var body: Color { colour(.body) }
    static var accent: Color { colour(.accent) }
    static var accentLight: Color { colour(.accentLight) }
    static var ink: Color { colour(.lcdInk) }
    static var legend: Color { colour(.legend) }
    static var cream: Color { colour(.legendOnGo) }

    static func colour(_ key: ThemePaletteKey) -> Color {
        Color(hex: MainActor.assumeIsolated { ThemeStore.shared.active.colour(key) })
    }

    static func lcdFont(_ size: CGFloat) -> Font {
        // Retro bundles VT323 (SIL Open Font License). Glyphs it lacks, such
        // as Korean, fall back to the system face.
        if let name = MainActor.assumeIsolated({ ThemeStore.shared.active.assetManifest.lcdFont }) {
            return .custom(name, fixedSize: size)
        }
        return .system(size: size * 0.8, weight: .medium, design: .monospaced)
    }

    static func legendFont(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy)
    }

    /// The keycap sprite for a key at a position: "desk_cap_plain".
    static func capArt(_ kind: RetroScreenKind, slotTone: String?, emphasis: KeyEmphasis?) -> String {
        let tone = MainActor.assumeIsolated {
            ThemeStore.shared.active.assetManifest.capArt(slotTone: slotTone, emphasis: emphasis?.rawValue)
        }
        return "\(kind.rawValue)_cap_\(tone)"
    }

    /// Lettering colour for a cap drawn with `capArt`.
    static func capLegend(_ art: String) -> Color {
        art.hasSuffix("_cap_go") ? cream : legend
    }

    static func image(_ name: String) -> UIImage {
        MainActor.assumeIsolated { ThemeStore.shared.image(name) }
    }
}

/// Which rendered screen to show.
typealias RetroScreenKind = DeckMode

struct RetroLayout: Decodable {
    let screens: [String: RetroScreen]

    static func screen(_ kind: RetroScreenKind) -> RetroScreen? {
        MainActor.assumeIsolated { ThemeStore.shared.layout?.screens[kind.rawValue] }
    }
}

/// Rects are [x, y, width, height] as fractions of the screen image.
/// Single lengths are fractions of its width.
struct RetroScreen: Decodable {
    struct Key: Decodable {
        let id: String
        /// The grid cell from gap to gap: where the cap sprite is drawn.
        let cell: [Double]
        /// The cap colour this position has in the render, for themes that
        /// colour keys by position.
        let tone: String?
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
        /// "#RRGGBB" of the pointer in the render. nil uses the accent.
        let pointerColor: String?
        /// Degrees, 0 is straight up, clockwise.
        let minAngle: Double
        let maxAngle: Double
    }

    /// An upright volume fader (Dark Soft Touch Desk and Full Deck). The
    /// panel and the empty groove are in the plate; the app draws the
    /// scale, the cyan level and the handle.
    struct VerticalFader: Decodable {
        /// The groove.
        let slot: [Double]
        /// x of the groove's middle.
        let x: Double
        /// y of the handle centre at 0 and at 1 (1 is higher up).
        let travel: [Double]
        /// Handle size, [width, height] as fractions of the image.
        let knob: [Double]
        /// Where the value sits on the handle, from its top (0) to its
        /// bottom (1): the middle of its bright cap.
        let knobAnchor: Double?
        let levelWidth: Double
        /// x from and to of the ten-percent ticks and of the others.
        let mainTicks: [Double]
        let minorTicks: [Double]
        /// Middle of the numbers.
        let labelX: Double
        /// Height of the numbers, as a fraction of the image height.
        let labelHeight: Double
    }

    struct Meter: Decodable {
        let hub: [Double]
        let length: Double
        let minAngle: Double
        let maxAngle: Double
        /// Where the plate prints the meter's name ("VU"), for themes that
        /// print it somewhere other than left of the hub, or more than
        /// once. Another gauge writes its name on the first and blanks
        /// the rest.
        let labels: [[Double]]?
        /// The colour of the meter face, for those patches.
        let face: String?
        /// The face inside the bezel, where the app draws the scale itself
        /// over `desk_meter_face.png` (tools/themes/make_meter_face.py).
        let faceRect: [Double]?
        /// The red zone's colour.
        let zone: String?
        let hubRadius: Double?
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
    let vfader: VerticalFader?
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
