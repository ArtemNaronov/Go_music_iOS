import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Atmospheric plinth behind the turntable — dark, quiet, no competing chrome.
/// Layout is strictly clipped to the proposed size so cover load never expands the sheet.
struct VinylBackgroundView: View {
    var coverImage: UIImage?

    @State private var backdropImage: UIImage?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size

            ZStack {
                Color(red: 0.04, green: 0.04, blue: 0.045)

                RadialGradient(
                    colors: [
                        Color(red: 0.14, green: 0.12, blue: 0.11).opacity(0.55),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 20,
                    endRadius: max(size.width, size.height) * 0.85
                )

                if let backdropImage {
                    Image(uiImage: backdropImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .opacity(0.22)
                        .scaleEffect(1.15)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .mask(
                            RadialGradient(
                                colors: [.white, .clear],
                                center: .center,
                                startRadius: 40,
                                endRadius: max(size.width, size.height) * 0.7
                            )
                        )
                        .allowsHitTesting(false)
                }

                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.05),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: 220
                        )
                    )
                    .frame(width: min(420, size.width * 1.1), height: 180)
                    .offset(y: size.height * 0.18)
                    .allowsHitTesting(false)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .task(id: coverImage.map { ObjectIdentifier($0) }) {
            let source = coverImage
            let blurred = await Task.detached(priority: .utility) {
                Self.makeBackdrop(from: source)
            }.value
            backdropImage = blurred
        }
    }

    /// Tiny pre-blurred bitmap — avoids live full-screen SwiftUI blur offscreen buffers.
    private nonisolated static func makeBackdrop(from image: UIImage?) -> UIImage? {
        guard let image, let cgImage = image.cgImage else { return nil }

        let maxSide: CGFloat = 64
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let scale = min(maxSide / max(width, 1), maxSide / max(height, 1), 1)
        let targetW = max(1, Int((width * scale).rounded()))
        let targetH = max(1, Int((height * scale).rounded()))

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetW, height: targetH), format: format)
        let small = renderer.image { _ in
            UIImage(cgImage: cgImage).draw(in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        }

        guard let smallCG = small.cgImage else { return small }

        let ciImage = CIImage(cgImage: smallCG)
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = ciImage.clampedToExtent()
        filter.radius = 6
        guard let output = filter.outputImage?.cropped(to: ciImage.extent) else { return small }

        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let blurredCG = context.createCGImage(output, from: output.extent) else { return small }
        return UIImage(cgImage: blurredCG)
    }
}
