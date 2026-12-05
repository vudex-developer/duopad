import SwiftUI
import DuoPadKit

struct PairingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showScanner = false
    @State private var pasted = ""
    @State private var error: String?
    @FocusState private var linkFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.white)
                    .padding(.top, 40)
                Text(verbatim: "VU:DECK").font(.largeTitle.bold()).foregroundStyle(.white)
                Text("Open VU:DECK Companion on your Mac and scan the QR code under Pair in its menu bar icon. Both devices must be on the same Wi-Fi network.")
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
                            .focused($linkFocused)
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
            // Put the keyboard away, or it covers the message.
            linkFocused = false
            error = String(localized: "That is not a VU:DECK pairing code.")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var postureOverride: String
    @State private var showPro = false
    @ObservedObject private var themes = ThemeStore.shared
    @State private var restoreNote: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(themes.registry.themes) { theme in
                        let installed = themes.installed.contains { $0.themeId == theme.themeId }
                        // Whether a theme may be used is the entitlement
                        // manager's call, through its store item.
                        let item = model.entitlements.catalog.item(kind: .theme, contentID: theme.themeId)
                        let allowed = item.map { model.entitlements.mayApply($0) } ?? false
                        Button {
                            if let item, !model.entitlements.apply(item) {
                                model.entitlements.gate(item.requirement, trigger: .premiumTheme)
                            }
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
                        .disabled(!installed)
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
                Section {
                    if model.entitlements.isPro {
                        Label("Pro unlocked", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Button("See What Pro Adds") { showPro = true }
                    }
                    if EntitlementManager.designStoreAvailable {
                        NavigationLink("Design Store") { DesignStoreView() }
                    }
                    Button("Restore Purchases") {
                        Task { restoreNote = await model.entitlements.restore() }
                    }
                } header: {
                    Text(EntitlementManager.designStoreAvailable ? "Pro and Designs" : "Pro")
                } footer: {
                    if let restoreNote { Text(restoreNote) }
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
                DevelopmentEntitlementSection(manager: model.entitlements)
                #endif
            }
            .sheet(isPresented: $showPro) { UpgradeSheet(trigger: .browse) }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

#if DEBUG
/// Development builds only. Two separate tools:
/// the plan preview and design review change how the app looks to the
/// developer, while test purchases exercise the same entitlement path a
/// real purchase takes.
private struct DevelopmentEntitlementSection: View {
    @ObservedObject var manager: EntitlementManager

    var body: some View {
        Section {
            Picker("Plan preview", selection: $manager.planPreview) {
                Text("Actual").tag(PlanPreview.actual)
                Text("Free").tag(PlanPreview.free)
                Text("Pro").tag(PlanPreview.pro)
            }
            Toggle("Design review: apply any design", isOn: $manager.designReview)
        } header: {
            Text("Developer Preview")
        } footer: {
            Text("Shows the app as another plan would see it, and lets every design be applied for review. Not a purchase, and not in the App Store build.")
        }
        Section {
            LabeledContent("Pro", value: manager.ledger.device.isPro ? "Test purchase" : "Not bought")
            LabeledContent("Design packs", value: "\(manager.ledger.device.ownedPacks.count)")
            Button("Forget Purchases on This Device") { manager.simulateForgetDevice() }
            Button("Clear All Test Purchases", role: .destructive) { manager.simulateReset() }
        } header: {
            Text("Test Purchases")
        } footer: {
            Text("Simulated purchases from the upgrade sheet and the Design Store. No payment is ever taken. Forget them here, then use Restore Purchases to test restoring.")
        }
    }
}
#endif
