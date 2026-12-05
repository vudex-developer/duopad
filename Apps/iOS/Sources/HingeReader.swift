import SwiftUI
import DuoPadKit

/// Publishes the hinge state on devices that have one. On other devices,
/// and on iOS versions before 27.1, the binding stays nil and the layout is
/// chosen from the canvas size alone.
struct HingeReader: ViewModifier {
    @Binding var status: HingeStatus?

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, newContext in
                guard let hinge = newContext.hinge else {
                    status = nil
                    return
                }
                switch hinge.status {
                case .closed: status = .closed
                case .partiallyOpen: status = .partiallyOpen
                case .fullyOpen: status = .fullyOpen
                @unknown default: status = .fullyOpen
                }
            }
        } else {
            content
        }
    }
}

extension View {
    func readHinge(into status: Binding<HingeStatus?>) -> some View {
        modifier(HingeReader(status: status))
    }
}

/// Tabletop layout: tiles above the fold, keys below it. On iOS 27.1 the
/// system places the two halves around the fold. Elsewhere it is a plain
/// vertical split, which is also what the debug posture override uses.
struct TabletopSplit<Upper: View, Lower: View>: View {
    @ViewBuilder var upper: Upper
    @ViewBuilder var lower: Lower

    var body: some View {
        if #available(iOS 27.1, *) {
            ArrangementView {
                upper
            } secondary: {
                lower
            }
            .arrangementViewStyle(.split)
        } else {
            VStack(spacing: 0) {
                upper.frame(maxHeight: .infinity)
                lower.frame(maxHeight: .infinity)
            }
        }
    }
}
