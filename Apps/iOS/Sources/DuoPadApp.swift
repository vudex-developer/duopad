import SwiftUI
import DuoPadKit

@main
struct DuoPadApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if let info = PairingInfo(url: url) { model.pair(with: info) }
                }
                // Have the click sounds and haptics ready before the first touch.
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active {
                        FeedbackEngine.shared.prepare()
                        // The licence is checked again each time the app comes forward.
                        Task { await model.entitlements.refreshFromStore() }
                    }
                }
        }
    }
}
