import SwiftUI
import DuoPadKit

@main
struct DuoPadMacApp: App {
    @StateObject private var model = CompanionModel()

    var body: some Scene {
        MenuBarExtra("DuoPad", systemImage: model.connectedDevices.isEmpty ? "square.grid.3x3" : "square.grid.3x3.fill") {
            MenuContent().environmentObject(model)
        }

        Window("DuoPad 페어링", id: "pairing") {
            PairingWindow().environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("DuoPad 키 편집", id: "deck") {
            DeckEditor().environmentObject(model)
        }
    }
}

struct MenuContent: View {
    @EnvironmentObject private var model: CompanionModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if model.connectedDevices.isEmpty {
            Text("연결된 기기 없음")
        } else {
            ForEach(model.connectedDevices, id: \.self) { Text("연결됨: \($0)") }
        }
        if !model.accessibilityGranted {
            Button("단축키 권한 허용하기…") { model.requestAccessibility() }
        }
        Divider()
        Button("페어링…") { open("pairing") }
        Button("키 편집…") { open("deck") }
        Divider()
        Button("DuoPad 종료") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func open(_ id: String) {
        openWindow(id: id)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
