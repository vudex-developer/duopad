import SwiftUI
import DuoPadKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.mode {
            case .unpaired:
                PairingView()
            case .demo, .paired:
                PadView()
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }
}
