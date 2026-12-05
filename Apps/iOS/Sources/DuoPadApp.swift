import SwiftUI
import DuoPadKit

@main
struct DuoPadApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if let info = PairingInfo(url: url) { model.pair(with: info) }
                }
        }
    }
}
