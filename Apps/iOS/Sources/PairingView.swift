import SwiftUI
import DuoPadKit

struct PairingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showScanner = false
    @State private var pasted = ""
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.white)
                    .padding(.top, 40)
                Text("DuoPad").font(.largeTitle.bold()).foregroundStyle(.white)
                Text("Mac에서 DuoPad 컴패니언을 열고 메뉴 막대의 ‘페어링’에 나오는 QR 코드를 스캔하세요. 두 기기는 같은 Wi-Fi에 있어야 합니다.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.7))

                Button {
                    showScanner = true
                } label: {
                    Label("QR 코드 스캔", systemImage: "qrcode.viewfinder")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)

                VStack(alignment: .leading, spacing: 8) {
                    Text("또는 페어링 링크 붙여넣기").font(.footnote).foregroundStyle(.white.opacity(0.6))
                    HStack {
                        TextField("duopad://pair?…", text: $pasted)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        Button("연결") { submit(pasted) }
                            .buttonStyle(.bordered)
                            .disabled(pasted.isEmpty)
                    }
                }

                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }

                Button("Mac 없이 둘러보기") { model.startDemo() }
                    .font(.callout)
                    .padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showScanner) {
            QRScannerView { code in
                showScanner = false
                submit(code)
            }
            .ignoresSafeArea()
        }
    }

    private func submit(_ text: String) {
        if let info = PairingInfo(string: text) {
            error = nil
            model.pair(with: info)
        } else {
            error = "DuoPad 페어링 코드가 아닙니다."
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var postureOverride: String
    @State private var showPro = false

    var body: some View {
        NavigationStack {
            Form {
                Section("DuoPad Pro") {
                    if model.ownsPro {
                        Label("Pro 사용 중", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Button("Pro 알아보기") { showPro = true }
                        Button("구매 복원") { Task { await model.store.restore() } }
                    }
                }
                if model.mode != .unpaired {
                  Section("연결") {
                    switch model.mode {
                    case .paired(let info):
                        LabeledContent("Mac", value: info.desktopName)
                        Button("페어링 해제", role: .destructive) {
                            model.unpair()
                            dismiss()
                        }
                    case .demo:
                        Button("데모 모드 끝내기") {
                            model.leaveDemo()
                            dismiss()
                        }
                    case .unpaired:
                        EmptyView()
                    }
                  }
                }
                Section {
                    Picker("레이아웃", selection: $postureOverride) {
                        Text("자동").tag("")
                        Text("접힘 (커버)").tag(Posture.cover.rawValue)
                        Text("탁상").tag(Posture.tabletop.rawValue)
                        Text("펼침").tag(Posture.flat.rawValue)
                    }
                } header: {
                    Text("레이아웃")
                } footer: {
                    Text("자동은 기기 자세와 화면 크기에 맞춰 바뀝니다. 접히지 않는 기기에서는 원하는 레이아웃을 직접 고를 수 있습니다.")
                }
            }
            .sheet(isPresented: $showPro) { ProSheet() }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } }
            }
        }
    }
}
