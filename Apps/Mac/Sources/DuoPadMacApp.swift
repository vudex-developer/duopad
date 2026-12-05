import SwiftUI
import DuoPadKit

@main
struct DuoPadMacApp: App {
    @StateObject private var model = CompanionModel()

    var body: some Scene {
        MenuBarExtra("VU:DECK", systemImage: model.connectedDevices.isEmpty ? "square.grid.3x3" : "square.grid.3x3.fill") {
            MenuContent().environmentObject(model)
        }

        Window("VU:DECK Pairing", id: "pairing") {
            PairingWindow().environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("VU:DECK Keys", id: "deck") {
            DeckEditor().environmentObject(model)
        }
    }
}

struct MenuContent: View {
    @EnvironmentObject private var model: CompanionModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if model.connectedDevices.isEmpty {
            Text("No device connected")
        } else {
            ForEach(model.connectedDevices, id: \.self) { Text("Connected: \($0)") }
        }
        if !model.accessibilityGranted {
            Button("Allow Shortcuts…") { model.requestAccessibility() }
        }
        Divider()
        Button("Pair…") { open("pairing") }
        Button("Edit Keys…") { open("deck") }
        Divider()
        Button("Quit VU:DECK Companion") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func open(_ id: String) {
        openWindow(id: id)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
