import CoreImage.CIFilterBuiltins
import SwiftUI

/// Turn iPhone access on or off, and show the code that pairs a phone.
struct PhoneAccessSheet: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("iPhone access").font(Theme.display(20))
            Toggle("Allow my iPhone to connect", isOn: Binding(
                get: { model.sharing?.enabled ?? false },
                set: { enabled in Task { await model.setPhoneAccess(enabled) } }))
                .toggleStyle(.switch)
            if let link = model.sharing?.link, let code = code(link) {
                Image(nsImage: code)
                    .interpolation(.none)
                    .padding(10)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Pairing code")
                Text("Scan with the iPhone Camera. Both devices must be on the same network.")
                Button("Copy the link") { model.copyPairingLink() }
                Text("Anyone holding this code can use your voices. Access stays on, even with this window closed, until you turn it off here. Turning it off disconnects every paired iPhone.")
                    .font(.caption).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Off. Nothing on your network can reach Vocula.")
                    .font(.callout).foregroundStyle(Theme.muted)
            }
            if let error = model.error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                Spacer()
                Button("Done") { model.showingPhoneAccess = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .tint(Theme.accent)
    }

    private func code(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 4, y: 4)),
              let image = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: output.extent.width, height: output.extent.height))
    }
}
