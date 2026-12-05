import SwiftUI
import AppKit
import CoreImage.CIFilterBuiltins
import DuoPadKit

struct PairingWindow: View {
    @EnvironmentObject private var model: CompanionModel

    var body: some View {
        VStack(spacing: 16) {
            Text("Scan this code with VU:DECK on your iPhone").font(.headline)
            if let pairing = model.pairing, let image = QRCode.image(for: pairing.url.absoluteString) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 240, height: 240)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    Button("Copy Pairing Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(pairing.url.absoluteString, forType: .string)
                    }
                    Button("New Code", role: .destructive) { model.resetPairing() }
                }
                Text("Both devices must be on the same Wi-Fi network. Treat this code like a password and do not show it to anyone else. If you make a new code, devices you already paired must scan again.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                ProgressView("Getting ready")
            }
            if !model.accessibilityGranted {
                Divider()
                VStack(spacing: 8) {
                    Label("Sending shortcuts needs Accessibility permission", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Open Settings") { model.requestAccessibility() }
                }
            }
            if model.meterState == .failed || model.meterState == .waiting {
                Divider()
                VStack(spacing: 8) {
                    Label(model.meterState == .failed
                          ? "The sound meter could not start. Allow System Audio Recording for VU:DECK Companion."
                          : "No sound measured yet. If the meter on your phone stays still while your Mac plays, allow System Audio Recording for VU:DECK Companion.",
                          systemImage: "waveform")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Open Settings") { model.openAudioSettings() }
                }
            }
        }
        .padding(24)
        .frame(width: 380)
    }
}

enum QRCode {
    static func image(for string: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

/// A plain editor for the MVP: rename keys, change the symbol and the action.
struct DeckEditor: View {
    @EnvironmentObject private var model: CompanionModel
    @State private var pageIndex = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Page", selection: $pageIndex) {
                    ForEach(Array(model.deck.pages.enumerated()), id: \.offset) { index, page in
                        Text(page.title).tag(index)
                    }
                }
                .frame(maxWidth: 240)
                Spacer()
                Button("Add Key") { addKey() }
                    .disabled(!model.canAddCustomKey)
                Button("Restore Defaults") {
                    pageIndex = 0
                    model.deck = DefaultDeck.mac
                }
            }
            Text("Keys nearer the top show first on smaller screens.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let limit = model.customKeyLimit {
                // The built-in keys are free and do not count.
                Text(model.keyLimitReached || !model.canAddCustomKey
                     ? "Your own keys: \(model.customKeyCount) of \(limit). The free plan includes \(limit). Pro, in the iPhone app, removes the limit. Built-in keys are not counted."
                     : "Your own keys: \(model.customKeyCount) of \(limit) on the free plan. Built-in keys are not counted.")
                    .font(.footnote)
                    .foregroundStyle(model.keyLimitReached ? Color.orange : Color.secondary)
            }

            if model.deck.pages.indices.contains(pageIndex) {
                List {
                    ForEach($model.deck.pages[pageIndex].bindings) { $binding in
                        BindingRow(binding: $binding)
                    }
                    .onMove { model.deck.pages[pageIndex].bindings.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { model.deck.pages[pageIndex].bindings.remove(atOffsets: $0) }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 720, minHeight: 480)
    }

    private func addKey() {
        guard model.deck.pages.indices.contains(pageIndex) else { return }
        let key = PadKey(title: "New Key", symbol: "star.fill")
        model.deck.pages[pageIndex].bindings.append(KeyBinding(key: key, action: .shortcut(KeyChord("a", [.command]))))
    }
}

private struct BindingRow: View {
    @Binding var binding: KeyBinding

    private enum Kind: String, CaseIterable, Identifiable {
        case shortcut = "Shortcut", app = "Open App", url = "Open URL", media = "Media", timer = "Timer"
        var id: String { rawValue }
    }

    private var kind: Kind {
        switch binding.action {
        case .shortcut, .none: return .shortcut
        case .launchApp: return .app
        case .openURL: return .url
        case .media: return .media
        case .timer: return .timer
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            presetMenu
            Image(systemName: binding.key.symbol).frame(width: 24)
            TextField("Name", text: $binding.key.title).frame(width: 120)
            TextField("SF Symbol", text: $binding.key.symbol).frame(width: 150)
            Picker("", selection: Binding(get: { kind }, set: { setKind($0) })) {
                ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .frame(width: 100)
            detail
        }
        .textFieldStyle(.roundedBorder)
    }

    /// Well-known apps installed on this Mac, and web presets. Picking one
    /// sets the name, a generic symbol, a neutral colour and the action;
    /// the key keeps its id.
    private var presetMenu: some View {
        Menu {
            ForEach(AppPresets.available(isInstalled: {
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
            })) { group in
                Section(group.name) {
                    ForEach(group.presets) { preset in
                        Button(preset.title) {
                            binding.key.title = preset.title
                            binding.key.symbol = preset.symbol
                            binding.key.tint = AppPreset.neutralTint
                            binding.action = preset.action
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "square.grid.2x2")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Use a preset for an app on this Mac")
    }

    private func setKind(_ kind: Kind) {
        switch kind {
        case .shortcut: binding.action = .shortcut(KeyChord("a", [.command]))
        case .app: binding.action = .launchApp(bundleID: "com.apple.Safari")
        case .url: binding.action = .openURL("https://")
        case .media: binding.action = .media(.playPause)
        case .timer: binding.action = .timer(.toggle)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch binding.action {
        case .shortcut(let chord):
            ForEach(KeyModifier.allCases, id: \.self) { modifier in
                Toggle(Self.glyph(modifier), isOn: Binding(
                    get: { chord.modifiers.contains(modifier) },
                    set: { on in
                        var mods = chord.modifiers.filter { $0 != modifier }
                        if on { mods.append(modifier) }
                        binding.action = .shortcut(KeyChord(chord.key, mods))
                    }
                ))
                .toggleStyle(.button)
            }
            TextField("Key", text: Binding(
                get: { chord.key },
                set: { binding.action = .shortcut(KeyChord($0.lowercased(), chord.modifiers)) }
            ))
            .frame(width: 70)
            if ActionRunner.keyCodes[chord.key.lowercased()] == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("Unknown key. Examples: a, 1, space, return, f5, left")
            }
        case .launchApp(let bundleID):
            TextField("Bundle ID", text: Binding(get: { bundleID }, set: { binding.action = .launchApp(bundleID: $0) }))
        case .openURL(let url):
            TextField("https://…", text: Binding(get: { url }, set: { binding.action = .openURL($0) }))
        case .media(let command):
            Picker("", selection: Binding(get: { command }, set: { binding.action = .media($0) })) {
                ForEach(MediaCommand.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
        case .timer(let command):
            Picker("", selection: Binding(get: { command }, set: { binding.action = .timer($0) })) {
                Text("Start/Pause").tag(TimerCommand.toggle)
                Text("Reset").tag(TimerCommand.reset)
            }
            .labelsHidden()
        case .none:
            EmptyView()
        }
    }

    private static func glyph(_ modifier: KeyModifier) -> String {
        switch modifier {
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        case .shift: return "⇧"
        case .function: return "fn"
        }
    }
}
