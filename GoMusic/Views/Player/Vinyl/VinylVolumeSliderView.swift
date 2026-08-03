import MediaPlayer
import SwiftUI
import UIKit

/// System volume row — speaker icons + styled hardware volume slider.
struct VinylVolumeSliderView: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))

            SystemVolumeSlider()
                .frame(height: 28)

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(.horizontal, 32)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Volume")
    }
}

/// Thin wrapper over `MPVolumeView` so the slider drives hardware volume.
private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsRouteButton = false
        view.showsVolumeSlider = true
        view.setVolumeThumbImage(Self.thumbImage(), for: .normal)
        view.setMinimumVolumeSliderImage(Self.trackImage(filled: true), for: .normal)
        view.setMaximumVolumeSliderImage(Self.trackImage(filled: false), for: .normal)
        view.tintColor = UIColor(red: 0.86, green: 0.74, blue: 0.52, alpha: 1)
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}

    private static func thumbImage() -> UIImage {
        let size = CGSize(width: 16, height: 16)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            UIColor(white: 0.92, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: rect)
        }
    }

    private static func trackImage(filled: Bool) -> UIImage {
        let size = CGSize(width: 4, height: 3)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let color = filled
                ? UIColor(red: 0.86, green: 0.74, blue: 0.52, alpha: 0.85)
                : UIColor(white: 1, alpha: 0.14)
            color.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 1.5).fill()
        }.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: 1.5, bottom: 0, right: 1.5))
    }
}

#Preview {
    VinylVolumeSliderView()
        .padding()
        .background(Color.black)
}
