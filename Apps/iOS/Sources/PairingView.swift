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
                Text("Open the DuoPad companion on your Mac and scan the QR code under Pair in its menu bar icon. Both devices must be on the same Wi-Fi network.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.7))

                Button {
                    showScanner = true
                } label: {
                    Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Or paste a pairing link").font(.footnote).foregroundStyle(.white.opacity(0.6))
                    HStack {
                        TextField("duopad://pair?…", text: $pasted)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        Button("Connect") { submit(pasted) }
                            .buttonStyle(.bordered)
                            .disabled(pasted.isEmpty)
                    }
                }

                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }

                Button("Try It Without a Mac") { model.startDemo() }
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
            error = "That is not a DuoPad pairing code."
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var postureOverride: String
    @State private var showPro = false
    @ObservedObject private var themes = ThemeStore.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(themes.registry.themes) { theme in
                        let installed = themes.installed.contains { $0.themeId == theme.themeId }
                        // Until the store decides per theme: a theme that is not
                        // free needs Pro. The demo and the development plan
                        // preview count as Pro, so every theme can be reviewed.
                        let allowed = theme.requiredEntitlement == "free" || model.plan.isPro
                        Button {
                            themes.select(theme.themeId)
                        } label: {
                            HStack {
                                Text(theme.themeName)
                                Spacer()
                                if theme.themeId == themes.activeThemeID {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                } else if !installed {
                                    Text("Coming soon").foregroundStyle(.secondary)
                                } else if !allowed {
                                    Text("Pro").foregroundStyle(.secondary)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                        .disabled(!installed || !allowed)
                    }
                } header: {
                    Text("Theme")
                }
                Section("Sound & Haptics") {
                    Toggle("Key sounds", isOn: $model.prefs.soundEnabled)
                    if model.prefs.soundEnabled {
                        LabeledContent("Volume") {
                            Slider(value: $model.prefs.soundVolume, in: 0...1)
                        }
                    }
                    Toggle("Haptics", isOn: $model.prefs.hapticEnabled)
                }
                Section("DuoPad Pro") {
                    if model.ownsPro {
                        Label("Pro unlocked", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Button("About Pro") { showPro = true }
                        Button("Restore Purchase") { Task { await model.store.restore() } }
                    }
                }
                if model.mode != .unpaired {
                  Section("Connection") {
                    switch model.mode {
                    case .paired(let info):
                        LabeledContent("Mac", value: info.desktopName)
                        Button("Unpair", role: .destructive) {
                            model.unpair()
                            dismiss()
                        }
                    case .demo:
                        Button("Leave Demo") {
                            model.leaveDemo()
                            dismiss()
                        }
                    case .unpaired:
                        EmptyView()
                    }
                  }
                }
                Section {
                    Picker("Layout", selection: $postureOverride) {
                        Text("Automatic").tag("")
                        Text("Pocket (cover)").tag(Posture.cover.rawValue)
                        Text("Desk").tag(Posture.tabletop.rawValue)
                        Text("Full deck").tag(Posture.flat.rawValue)
                    }
                } header: {
                    Text("Layout")
                } footer: {
                    Text("Automatic follows how the device is folded and the screen size. On a device that does not fold, pick the layout you want.")
                }
                #if DEBUG
                // Development builds only: see the app as a free or a Pro
                // user would, without a purchase.
                Section {
                    Picker("Plan preview", selection: $model.planPreview) {
                        Text("Actual").tag("")
                        Text("Free").tag("free")
                        Text("Pro").tag("pro")
                    }
                } header: {
                    Text("Development")
                } footer: {
                    Text("Not in the App Store build.")
                }
                #endif
            }
            .sheet(isPresented: $showPro) { ProSheet() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
