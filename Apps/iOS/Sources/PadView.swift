import SwiftUI
import UIKit
import DuoPadKit

/// Chooses the rendered screen for the current posture and hosts the sheets.
struct PadView: View {
    @EnvironmentObject private var model: AppModel
    /// Redraws the screen when the theme changes.
    @ObservedObject private var themes = ThemeStore.shared
    @State private var hinge: HingeStatus?
    @State private var screenIndex = 0
    @State private var showSettings = false
    /// Debug aid for the simulator and for non-foldable devices.
    @AppStorage("postureOverride") private var postureOverride = ""

    var body: some View {
        // The outer reader keeps the safe area so the screen can be told
        // where the cover's camera is. The inner one fills the whole screen.
        GeometryReader { safe in
            GeometryReader { geo in
                let size = geo.size
                let detected = PostureResolver.resolve(hinge: hinge, width: size.width, height: size.height)
                let posture = model.plan.effectivePosture(Posture(rawValue: postureOverride) ?? detected)
                let kind = Self.screen(for: posture, landscape: size.width > size.height)
                let capacity = RetroLayout.screen(kind)?.capacity ?? 8
                let deck = DeckContext(
                    pages: pages, pageID: currentPage?.id,
                    screens: Paginator.screens(of: currentPage?.keys ?? [], capacity: capacity),
                    screenIndex: min(screenIndex, max(0, Paginator.screens(of: currentPage?.keys ?? [], capacity: capacity).count - 1)),
                    setScreen: { screenIndex = $0 },
                    selectPage: { model.prefs.currentPageID = $0; screenIndex = 0 },
                    openSettings: { showSettings = true },
                    openPro: { model.entitlements.requestUpgrade(.browse) })

                RetroDeckView(kind: kind, deck: deck, leadingInset: safe.safeAreaInsets.leading,
                              topInset: Self.cameraBand(posture: posture, size: size, insets: safe.safeAreaInsets),
                              cameraOnTrailing: safe.safeAreaInsets.trailing >= safe.safeAreaInsets.leading)
                    // A new theme or screen is a different picture; values
                    // live in the model, so nothing is reset by the swap.
                    .id("\(themes.activeThemeID)/\(kind.rawValue)")
                    .transition(.opacity)
                    .onAppear { model.activeMode = kind }
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.25), value: themes.activeThemeID)
        }
        // The plate fills the screen, and the clock would sit on the link lamp.
        .statusBarHidden()
        .readHinge(into: $hinge)
        .sheet(isPresented: $showSettings) { SettingsView(postureOverride: $postureOverride) }
        .sheet(item: Binding(get: { model.entitlements.upgradePrompt },
                             set: { model.entitlements.upgradePrompt = $0 })) { trigger in
            UpgradeSheet(trigger: trigger)
        }
    }

    /// On the folded cover held upright the camera sits in a top corner, and
    /// the system reports it as an inset on that side only. The screen image
    /// is moved below a band of the same size instead of being squeezed
    /// sideways.
    static func cameraBand(posture: Posture, size: CGSize, insets: EdgeInsets) -> CGFloat {
        guard posture == .cover, size.height > size.width else { return 0 }
        return max(insets.top, insets.leading, insets.trailing)
    }

    /// Pocket is the folded cover screen on its side. Desk is the half-open
    /// device standing like a laptop, and also any upright screen (the
    /// folded cover held upright, the open device held upright), because
    /// it is the one tall render. Full is the open device on its side.
    ///
    /// All three screens are part of the free plan.
    static func screen(for posture: Posture, landscape: Bool) -> RetroScreenKind {
        switch posture {
        case .cover: return landscape ? .pocket : .desk
        case .tabletop: return .desk
        case .flat: return landscape ? .full : .desk
        }
    }

    private var pages: [PadPage] { model.plan.visiblePages(model.deck) }

    private var currentPage: PadPage? {
        pages.first { $0.id == model.prefs.currentPageID } ?? pages.first
    }
}

/// What a screen needs to draw keys and move between pages.
///
/// A deck has pages (the chips), and a page with more keys than the screen
/// holds is split into screens (the PAGE counter).
struct DeckContext {
    let pages: [PadPage]
    let pageID: String?
    let screens: [[PadKey]]
    let screenIndex: Int
    let setScreen: (Int) -> Void
    let selectPage: (String) -> Void
    let openSettings: () -> Void
    let openPro: () -> Void

    var currentKeys: [PadKey] {
        screens.indices.contains(screenIndex) ? screens[screenIndex] : []
    }

    private var pageIndex: Int {
        pages.firstIndex { $0.id == pageID } ?? 0
    }

    /// Chip 0 is the page on show, chip 1 the page after it.
    func chipPage(_ chip: Int) -> PadPage? {
        guard !pages.isEmpty else { return nil }
        if chip == 0 { return pages[pageIndex] }
        guard pages.count > 1 else { return nil }
        return pages[(pageIndex + chip) % pages.count]
    }

    func nextScreen() {
        guard screens.count > 1 else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        setScreen((screenIndex + 1) % screens.count)
    }

    /// How many stops `advance` cycles through. Approximate when other pages
    /// also need more than one screen, which only matters for hiding the control.
    var stepCount: Int { max(1, screens.count) + max(0, pages.count - 1) }

    /// For screens with no chips: the next screen of this page, then the next page.
    func advance() {
        UISelectionFeedbackGenerator().selectionChanged()
        if screenIndex + 1 < screens.count {
            setScreen(screenIndex + 1)
        } else if pages.count > 1 {
            selectPage(pages[(pageIndex + 1) % pages.count].id)
        } else {
            setScreen(0)
        }
    }

    private func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    var pageLabel: String {
        let total = max(1, screens.count)
        let current = min(screenIndex, total - 1) + 1
        return total > 1 ? "PAGE \(two(current)) / \(two(total))" : "PAGE \(two(current))"
    }

    var shortPageLabel: String {
        let title = pages.isEmpty ? "" : pages[pageIndex].title.uppercased()
        return screens.count > 1 ? "\(title) \(screenIndex + 1)/\(screens.count)" : title
    }
}

extension AppModel {
    /// A binding for the volume dial that also tells the Mac.
    var volumeBinding: Binding<Double> {
        Binding(
            get: { self.volumeDial?.value ?? 0 },
            set: { value in
                if let dial = self.volumeDial { self.setDial(dial, to: value) }
            })
    }

    var volumeText: String { "VOL \(Int(((volumeDial?.value ?? 0) * 100).rounded()))%" }

    var songTitle: String { tiles.nowPlaying?.title ?? "--" }
    var songIsPlaying: Bool { tiles.nowPlaying?.isPlaying == true }
    var timerIsActive: Bool { tiles.timer.isRunning || tiles.timer.elapsed > 0 }
    var frontAppName: String { (tiles.frontApp?.name ?? "--").uppercased() }
}
