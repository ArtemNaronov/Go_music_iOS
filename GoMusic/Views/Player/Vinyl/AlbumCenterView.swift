import SwiftUI

/// Circular album label seated in the spindle hole of the disc.
struct AlbumCenterView: View {
    let coverImage: UIImage?
    let coverToken: Int
    var size: CGFloat = 118
    var namespace: Namespace.ID?

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.16, green: 0.14, blue: 0.13),
                            Color(red: 0.08, green: 0.07, blue: 0.07)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Group {
                if let coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size * 0.86, height: size * 0.86)
                        .clipped()
                } else {
                    ZStack {
                        Color(white: 0.12)
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.28, weight: .light))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .frame(width: size * 0.86, height: size * 0.86)
                }
            }
            .frame(width: size * 0.86, height: size * 0.86)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(red: 0.78, green: 0.68, blue: 0.48).opacity(0.55),
                                Color(red: 0.42, green: 0.36, blue: 0.28).opacity(0.35)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.25
                    )
            }

            // Spindle pin.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(white: 0.55),
                            Color(white: 0.22)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 5
                    )
                )
                .frame(width: 7, height: 7)
                .shadow(color: .black.opacity(0.45), radius: 1, y: 0.5)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        .animation(nil, value: coverToken)
        .modifier(VinylMatchedGeometryModifier(namespace: namespace))
    }
}

private struct VinylMatchedGeometryModifier: ViewModifier {
    var namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(
                id: "vinyl.album.cover",
                in: namespace,
                properties: .frame,
                isSource: true
            )
        } else {
            content
        }
    }
}

#Preview {
    AlbumCenterView(coverImage: nil, coverToken: 0)
        .padding()
        .background(Color.black)
}
