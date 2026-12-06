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
