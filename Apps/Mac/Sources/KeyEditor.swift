import SwiftUI
import AppKit
import DuoPadKit

// The "VU:DECK Keys" window. The keys sit in a list on the left. Picking one
// opens it on the right, where the user names it, picks an icon and says
// what it does in plain words: record a shortcut by pressing it, choose an
// installed app from a searchable list, or pick a media or timer command.
// Only the editor changed: the deck format and the protocol are the same.

struct DeckEditor: View {
    @EnvironmentObject private var model: CompanionModel
    @State private var pageIndex = 0
    @State private var selection: String?
    @State private var confirmRestore = false
    /// Which phone screen the preview shows. An editor setting only: it is
    /// not sent to the phone.
    @AppStorage("editorPreviewLayout") private var layout = PreviewLayout.desk

    private var bindings: [KeyBinding] {
        model.deck.pages.indices.contains(pageIndex) ? model.deck.pages[pageIndex].bindings : []
    }

    private var selectedIndex: Int? {
        guard let selection else { return nil }
        return bindings.firstIndex { $0.key.id == selection }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                keyList.frame(width: 280)
                Divider()
                VStack(spacing: 0) {
                    PadPreview(keys: bindings.map(\.key), layout: layout, selection: $selection,
                               swap: swapKeys, moveTo: moveKey,
                               add: model.canAddCustomKey ? { addKey($0) } : nil)
                        .padding([.horizontal, .top], 16)
                    if let index = selectedIndex {
                        KeyInspector(binding: $model.deck.pages[pageIndex].bindings[index])
                            .id(bindings[index].key.id)
                    } else {
                        ContentUnavailableView("Select a key",
                                               systemImage: "keyboard",
                                               description: Text("Pick a key on the left to change its name, icon and what it does."))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 960, minHeight: 760)
        .onAppear { if selection == nil { selection = bindings.first?.key.id } }
        .onChange(of: pageIndex) { _, _ in selection = bindings.first?.key.id }
        .confirmationDialog("Restore the default keys?", isPresented: $confirmRestore) {
            Button("Restore Defaults", role: .destructive) {
                pageIndex = 0
                model.deck = DefaultDeck.mac
                selection = model.deck.pages.first?.bindings.first?.key.id
            }
        } message: {
            Text("All pages go back to the keys VU:DECK started with. Keys you added or changed are removed.")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Picker("Page", selection: $pageIndex) {
                ForEach(Array(model.deck.pages.enumerated()), id: \.offset) { index, page in
                    Text(page.title).tag(index)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if let limit = model.customKeyLimit {
                // The built-in keys are free and do not count.
                Label("Your own keys: \(model.customKeyCount) of \(limit)", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(model.keyLimitReached ? Color.orange : Color.secondary)
                    .help("The free plan includes \(limit) keys of your own. Built-in keys are not counted. Pro, in the iPhone app, removes the limit.")
            }
            Spacer()
            Picker("Preview", selection: $layout) {
                ForEach(PreviewLayout.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Which iPhone screen the preview shows")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var keyList: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(Array(bindings.enumerated()), id: \.element.id) { offset, binding in
                    KeyListRow(binding: binding, place: layout.place(of: offset, count: bindings.count))
                        .tag(binding.key.id)
                        // Also lets a row be dragged onto the preview above.
                        .itemProvider { NSItemProvider(object: binding.key.id as NSString) }
                        .contextMenu {
                            Button("Delete Key", role: .destructive) { delete(binding.key.id) }
                        }
                }
                .onMove { model.deck.pages[pageIndex].bindings.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { model.deck.pages[pageIndex].bindings.remove(atOffsets: $0) }
            }
            .listStyle(.sidebar)
            Divider()
            HStack(spacing: 8) {
                Button { addKey(.shortcut) } label: { Image(systemName: "plus") }
                    .disabled(!model.canAddCustomKey)
                    .help(model.canAddCustomKey ? "Add a key" : "The free plan's key limit is reached")
                Button { if let selection { delete(selection) } } label: { Image(systemName: "minus") }
                    .disabled(selectedIndex == nil)
                    .help("Delete the selected key")
                Spacer()
                Button("Restore Defaults…") { confirmRestore = true }
            }
            .buttonStyle(.borderless)
            .padding(8)
            Text("Drag to reorder. Keys nearer the top show first on smaller screens.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .bottom], 8)
        }
    }

    private func addKey(_ kind: NewKeyKind = .shortcut) {
        guard model.deck.pages.indices.contains(pageIndex) else { return }
        let key: PadKey
        let action: KeyAction
        switch kind {
        case .shortcut:
            key = PadKey(title: "New Key", symbol: "star")
            action = .shortcut(KeyChord("a", [.command]))
        case .app:
            // An empty app opens the app chooser as soon as the key is shown.
            key = PadKey(title: "New Key", symbol: "star")
            action = .launchApp(bundleID: "")
        case .website:
            key = PadKey(title: "Website", symbol: "globe")
            action = .openURL("https://")
        }
        model.deck.pages[pageIndex].bindings.append(KeyBinding(key: key, action: action))
        // The model refuses the edit when the key limit is reached.
        if bindings.contains(where: { $0.key.id == key.id }) { selection = key.id }
    }

    /// Dropping one key on another in the preview swaps the two.
    private func swapKeys(_ a: String, _ b: String) {
        guard a != b, let i = bindings.firstIndex(where: { $0.key.id == a }),
              let j = bindings.firstIndex(where: { $0.key.id == b }) else { return }
        model.deck.pages[pageIndex].bindings.swapAt(i, j)
        selection = a
    }

    /// Dropping a key on an empty place in the preview moves it there (or
    /// to the end of the page when the place is past the last key).
    private func moveKey(_ id: String, to target: Int) {
        guard let from = bindings.firstIndex(where: { $0.key.id == id }) else { return }
        let to = min(target, bindings.count - 1)
        guard from != to else { return }
        let item = model.deck.pages[pageIndex].bindings.remove(at: from)
        model.deck.pages[pageIndex].bindings.insert(item, at: to)
        selection = id
    }

    private func delete(_ id: String) {
        guard let index = bindings.firstIndex(where: { $0.key.id == id }) else { return }
        model.deck.pages[pageIndex].bindings.remove(at: index)
        selection = bindings.indices.contains(index) ? bindings[index].key.id : bindings.last?.key.id
    }
}

// MARK: - List row

private struct KeyListRow: View {
    let binding: KeyBinding
    /// Where the key sits on the previewed screen, such as "R1 C3".
    var place: String = ""

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: binding.key.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.22)))
            VStack(alignment: .leading, spacing: 1) {
                Text(binding.key.title).lineLimit(1)
                Text(ActionText.summary(binding.action))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(place)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Inspector

private struct KeyInspector: View {
    @Binding var binding: KeyBinding
    @State private var choosingApp = false

    enum Kind: String, CaseIterable, Identifiable {
        case shortcut, app, url, media, timer
        var id: String { rawValue }
        var title: String {
            switch self {
            case .shortcut: return "Press a keyboard shortcut"
            case .app: return "Open an app"
            case .url: return "Open a website"
            case .media: return "Control music and volume"
            case .timer: return "Focus timer"
            }
        }
        var symbol: String {
            switch self {
            case .shortcut: return "command"
            case .app: return "app"
            case .url: return "globe"
            case .media: return "playpause"
            case .timer: return "timer"
            }
        }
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
        Form {
            Section("Key") {
                TextField("Name", text: $binding.key.title, prompt: Text("Shown on the key"))
                LabeledContent("Icon") { SymbolPicker(symbol: $binding.key.symbol) }
            }
            Section("When pressed") {
                Picker("Action", selection: Binding(get: { kind }, set: { setKind($0) })) {
                    ForEach(Kind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                detail
            }
        }
        .formStyle(.grouped)
        .onAppear {
            // A key just added for an app: go straight to choosing it.
            if case .launchApp(let id) = binding.action, id.isEmpty { choosingApp = true }
        }
        .sheet(isPresented: $choosingApp) {
            AppChooser { app in
                let oldName = currentAppName
                binding.action = .launchApp(bundleID: app.bundleID)
                // Name the key after the app unless the user already named it.
                if ["", "New Key", oldName].contains(binding.key.title) { binding.key.title = app.name }
                if binding.key.symbol == "star" { binding.key.symbol = "app" }
            }
        }
    }

    private var currentAppName: String? {
        if case .launchApp(let id) = binding.action { return InstalledApps.name(for: id) }
        return nil
    }

    private func setKind(_ kind: Kind) {
        guard kind != self.kind else { return }
        switch kind {
        case .shortcut: binding.action = .shortcut(KeyChord("a", [.command]))
        case .app:
            binding.action = .launchApp(bundleID: "")
            choosingApp = true
        case .url: binding.action = .openURL("https://")
        case .media: binding.action = .media(.playPause)
        case .timer: binding.action = .timer(.toggle)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch binding.action {
        case .shortcut(let chord):
            LabeledContent("Shortcut") {
                ShortcutRecorder(chord: Binding(get: { chord }, set: { binding.action = .shortcut($0) }))
            }
            Text("Click the box, then press the keys on your Mac keyboard. The shortcut goes to the app in front.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .launchApp(let bundleID):
            LabeledContent("App") {
                HStack(spacing: 8) {
                    if let app = InstalledApps.app(for: bundleID) {
                        Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                        Text(app.name)
                    } else {
                        Text(bundleID.isEmpty ? "No app chosen" : "Not installed on this Mac")
                            .foregroundStyle(.secondary)
                    }
                    Button("Choose…") { choosingApp = true }
                    PresetMenu(binding: $binding)
                }
            }
        case .openURL(let url):
            TextField("Address", text: Binding(get: { url }, set: { binding.action = .openURL($0) }),
                      prompt: Text("https://example.com"))
            if !(url.hasPrefix("https://") || url.hasPrefix("http://")) || url.count < 10 {
                Text("Enter a full web address that starts with https://")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        case .media(let command):
            Picker("Command", selection: Binding(get: { command }, set: { binding.action = .media($0) })) {
                ForEach(MediaCommand.allCases, id: \.self) { Text(ActionText.media($0)).tag($0) }
            }
        case .timer(let command):
            Picker("Command", selection: Binding(get: { command }, set: { binding.action = .timer($0) })) {
                Text("Start or pause").tag(TimerCommand.toggle)
                Text("Reset").tag(TimerCommand.reset)
            }
        case .none:
            EmptyView()
        }
    }
}

/// Popular apps installed on this Mac, and web presets. Picking one sets the
/// name, a generic symbol, a neutral colour and the action; the key keeps its id.
private struct PresetMenu: View {
    @Binding var binding: KeyBinding

    var body: some View {
        Menu("Popular") {
            ForEach(AppPresets.available(isInstalled: { InstalledApps.url(for: $0) != nil })) { group in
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
        }
        .fixedSize()
        .help("Popular apps on this Mac")
    }
}

// MARK: - Icon picker

private struct SymbolPicker: View {
    @Binding var symbol: String
    @State private var open = false

    static let choices = [
        "star", "heart", "bolt", "flame", "sparkles", "lightbulb", "bell", "bookmark",
        "play", "pause", "playpause", "forward", "backward", "gobackward.5", "goforward.5", "music.note",
        "speaker.wave.2", "speaker.slash", "mic", "mic.slash", "video", "camera", "photo", "record.circle",
        "doc", "doc.on.doc", "folder", "tray", "paperplane", "envelope", "bubble.left", "phone",
        "magnifyingglass", "scissors", "pencil", "paintbrush", "trash", "square.and.arrow.down", "square.and.arrow.up", "link",
        "arrow.uturn.backward", "arrow.uturn.forward", "arrow.clockwise", "command", "keyboard", "terminal", "chevron.left.forwardslash.chevron.right", "hammer",
        "globe", "safari", "app", "square.grid.2x2", "rectangle.on.rectangle", "macwindow", "display", "lock",
        "timer", "clock", "calendar", "checkmark.circle", "xmark.circle", "plus", "minus", "gearshape",
    ]

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).frame(width: 18)
                Text("Change…")
            }
        }
        .popover(isPresented: $open, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 4), count: 8), spacing: 4) {
                    ForEach(Self.choices, id: \.self) { name in
                        Button {
                            symbol = name
                            open = false
                        } label: {
                            Image(systemName: name)
                                .font(.system(size: 15))
                                .frame(width: 34, height: 30)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(name == symbol ? Color.accentColor.opacity(0.3) : Color.clear))
                        }
                        .buttonStyle(.plain)
                        .help(name)
                    }
                }
                TextField("Other SF Symbol name", text: $symbol)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(12)
            .frame(width: 310)
        }
    }
}

// MARK: - Shortcut recorder

/// Click, then press the shortcut. Escape on its own cancels.
private struct ShortcutRecorder: View {
    @Binding var chord: KeyChord
    @State private var recording = false
    @State private var monitor: Any?
    @State private var typing = false

    /// Key names the companion can send, by macOS virtual key code.
    private static let names: [Int: String] = Dictionary(
        ActionRunner.keyCodes.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })

    var body: some View {
        HStack(spacing: 8) {
            Button { recording ? stop() : start() } label: {
                Text(recording ? "Press keys…" : ActionText.chord(chord))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .frame(minWidth: 120)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.bordered)
            .tint(recording ? .accentColor : nil)
            .help("Click, then press the shortcut. Escape cancels.")
            Button { typing.toggle() } label: { Image(systemName: "keyboard") }
                .buttonStyle(.borderless)
                .help("Type the key and modifiers by hand")
                .popover(isPresented: $typing) { manual.padding(12) }
            if ActionRunner.keyCodes[chord.key.lowercased()] == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("Unknown key. Examples: a, 1, space, return, f5, left")
            }
        }
        .onDisappear { stop() }
    }

    private var manual: some View {
        HStack(spacing: 6) {
            ForEach(KeyModifier.allCases, id: \.self) { modifier in
                Toggle(ActionText.glyph(modifier), isOn: Binding(
                    get: { chord.modifiers.contains(modifier) },
                    set: { on in
                        var mods = chord.modifiers.filter { $0 != modifier }
                        if on { mods.append(modifier) }
                        chord = KeyChord(chord.key, mods)
                    }
                ))
                .toggleStyle(.button)
            }
            TextField("Key", text: Binding(get: { chord.key }, set: { chord = KeyChord($0.lowercased(), chord.modifiers) }))
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
        }
    }

    private func start() {
        stop()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { record(event) }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    private func record(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53, flags.isDisjoint(with: [.command, .option, .control, .shift]) {
            stop()
            return
        }
        guard let name = Self.names[Int(event.keyCode)] else {
            NSSound.beep()
            return
        }
        var mods: [KeyModifier] = []
        if flags.contains(.control) { mods.append(.control) }
        if flags.contains(.option) { mods.append(.option) }
        if flags.contains(.shift) { mods.append(.shift) }
        if flags.contains(.command) { mods.append(.command) }
        chord = KeyChord(name, mods)
        stop()
    }
}

// MARK: - App chooser

struct InstalledApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let url: URL
    var id: String { bundleID }
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }
}

enum InstalledApps {
    static func url(for bundleID: String) -> URL? {
        bundleID.isEmpty ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func app(for bundleID: String) -> InstalledApp? {
        guard let url = url(for: bundleID) else { return nil }
        return InstalledApp(bundleID: bundleID, name: displayName(url), url: url)
    }

    static func name(for bundleID: String) -> String? { app(for: bundleID)?.name }

    private static func displayName(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Apps in the usual folders and one level of subfolders (Utilities and
    /// vendor folders), sorted by name, one entry per bundle ID.
    static func all() -> [InstalledApp] {
        let fm = FileManager.default
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        var found: [String: InstalledApp] = [:]
        func add(_ url: URL) {
            guard let id = Bundle(url: url)?.bundleIdentifier, found[id] == nil else { return }
            found[id] = InstalledApp(bundleID: id, name: displayName(url), url: url)
        }
        for root in roots {
            let items = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil,
                                                     options: [.skipsHiddenFiles])) ?? []
            for item in items {
                if item.pathExtension == "app" {
                    add(item)
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    let inner = (try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil,
                                                             options: [.skipsHiddenFiles])) ?? []
                    inner.filter { $0.pathExtension == "app" }.forEach(add)
                }
            }
        }
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private struct AppChooser: View {
    let onPick: (InstalledApp) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [InstalledApp] = []
    @State private var query = ""
    @State private var selection: String?

    private var shown: [InstalledApp] {
        query.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search apps", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(12)
            List(shown, selection: $selection) { app in
                HStack(spacing: 10) {
                    Image(nsImage: app.icon).resizable().frame(width: 24, height: 24)
                    Text(app.name)
                }
                .tag(app.bundleID)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { pick(app) }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Choose") {
                    if let app = shown.first(where: { $0.bundleID == selection }) { pick(app) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
            .padding(12)
        }
        .frame(width: 380, height: 460)
        .task { apps = InstalledApps.all() }
    }

    private func pick(_ app: InstalledApp) {
        onPick(app)
        dismiss()
    }
}

// MARK: - Plain-language text

enum ActionText {
    static func summary(_ action: KeyAction) -> String {
        switch action {
        case .shortcut(let keys): return "Shortcut " + chord(keys)
        case .launchApp(let id): return InstalledApps.name(for: id).map { "Opens \($0)" } ?? "Opens an app"
        case .openURL(let url):
            return URL(string: url)?.host().map { "Opens \($0)" } ?? "Opens a website"
        case .media(let command): return media(command)
        case .timer(let command): return command == .toggle ? "Timer start or pause" : "Timer reset"
        case .none: return "Does nothing"
        }
    }

    static func chord(_ chord: KeyChord) -> String {
        let order: [KeyModifier] = [.function, .control, .option, .shift, .command]
        let mods = order.filter(chord.modifiers.contains).map(glyph).joined()
        return mods + keyName(chord.key)
    }

    static func keyName(_ key: String) -> String {
        switch key.lowercased() {
        case "left": return "←"
        case "right": return "→"
        case "up": return "↑"
        case "down": return "↓"
        case "return": return "↩"
        case "tab": return "⇥"
        case "space": return "Space"
        case "delete": return "⌫"
        case "escape": return "Esc"
        case "pageup": return "Page Up"
        case "pagedown": return "Page Down"
        case "home": return "Home"
        case "end": return "End"
        default: return key.uppercased()
        }
    }

    static func glyph(_ modifier: KeyModifier) -> String {
        switch modifier {
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        case .shift: return "⇧"
        case .function: return "fn"
        }
    }

    static func media(_ command: MediaCommand) -> String {
        switch command {
        case .playPause: return "Play or pause"
        case .next: return "Next track"
        case .previous: return "Previous track"
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .mute: return "Mute"
        }
    }
}
