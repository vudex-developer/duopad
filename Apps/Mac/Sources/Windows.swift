import SwiftUI
import CoreImage.CIFilterBuiltins
import DuoPadKit

struct PairingWindow: View {
    @EnvironmentObject private var model: CompanionModel

    var body: some View {
        VStack(spacing: 16) {
            Text("아이폰의 DuoPad에서 이 코드를 스캔하세요").font(.headline)
            if let pairing = model.pairing, let image = QRCode.image(for: pairing.url.absoluteString) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 240, height: 240)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    Button("페어링 링크 복사") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(pairing.url.absoluteString, forType: .string)
                    }
                    Button("코드 새로 만들기", role: .destructive) { model.resetPairing() }
                }
                Text("두 기기는 같은 Wi-Fi에 있어야 합니다. 이 코드는 비밀번호와 같으니 다른 사람에게 보여 주지 마세요. 코드를 새로 만들면 이미 연결한 기기도 다시 스캔해야 합니다.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                ProgressView("준비 중")
            }
            if !model.accessibilityGranted {
                Divider()
                VStack(spacing: 8) {
                    Label("단축키를 보내려면 손쉬운 사용 권한이 필요합니다", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("권한 설정 열기") { model.requestAccessibility() }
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
                Picker("페이지", selection: $pageIndex) {
                    ForEach(Array(model.deck.pages.enumerated()), id: \.offset) { index, page in
                        Text(page.title).tag(index)
                    }
                }
                .frame(maxWidth: 240)
                Spacer()
                Button("키 추가") { addKey() }
                Button("기본값으로 되돌리기") {
                    pageIndex = 0
                    model.deck = DefaultDeck.mac
                }
            }
            Text("위에 있는 키일수록 작은 화면에서 먼저 보입니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)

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
        let key = PadKey(title: "새 키", symbol: "star.fill")
        model.deck.pages[pageIndex].bindings.append(KeyBinding(key: key, action: .shortcut(KeyChord("a", [.command]))))
    }
}

private struct BindingRow: View {
    @Binding var binding: KeyBinding

    private enum Kind: String, CaseIterable, Identifiable {
        case shortcut = "단축키", app = "앱 실행", url = "URL 열기", media = "미디어", timer = "타이머"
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
            Image(systemName: binding.key.symbol).frame(width: 24)
            TextField("이름", text: $binding.key.title).frame(width: 120)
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
            TextField("키", text: Binding(
                get: { chord.key },
                set: { binding.action = .shortcut(KeyChord($0.lowercased(), chord.modifiers)) }
            ))
            .frame(width: 70)
            if ActionRunner.keyCodes[chord.key.lowercased()] == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("알 수 없는 키입니다. 예: a, 1, space, return, f5, left")
            }
        case .launchApp(let bundleID):
            TextField("번들 ID", text: Binding(get: { bundleID }, set: { binding.action = .launchApp(bundleID: $0) }))
        case .openURL(let url):
            TextField("https://…", text: Binding(get: { url }, set: { binding.action = .openURL($0) }))
        case .media(let command):
            Picker("", selection: Binding(get: { command }, set: { binding.action = .media($0) })) {
                ForEach(MediaCommand.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
        case .timer(let command):
            Picker("", selection: Binding(get: { command }, set: { binding.action = .timer($0) })) {
                Text("시작/일시정지").tag(TimerCommand.toggle)
                Text("초기화").tag(TimerCommand.reset)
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
