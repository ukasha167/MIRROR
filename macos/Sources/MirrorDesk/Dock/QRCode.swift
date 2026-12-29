import CoreImage.CIFilterBuiltins
import SwiftUI

/// Black on white in light and dark mode, with the white edge that a camera needs.
struct QRCode: View {
    let text: String

    var body: some View {
        if let picture = Self.picture(text) {
            Image(decorative: picture, scale: 1).interpolation(.none).resizable().frame(width: 168, height: 168)
                .padding(16).background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel(words("QR code for pairing"))
        }
    }

    /// One pixel for each square of the code.
    static func picture(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage else { return nil }
        return CIContext(options: [.useSoftwareRenderer: true]).createCGImage(image, from: image.extent)
    }
}
