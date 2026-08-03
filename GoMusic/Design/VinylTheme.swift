import SwiftUI
import UIKit

/// Visual language for the vinyl-first personal player.
enum VinylTheme {
    // MARK: - Surfaces

    static let void = Color(red: 0.02, green: 0.02, blue: 0.025)
    static let plinth = Color(red: 0.04, green: 0.04, blue: 0.045)
    static let elevated = Color(red: 0.08, green: 0.08, blue: 0.09)
    static let dockFill = Color.white.opacity(0.08)

    // MARK: - Ink

    static let primaryText = Color(red: 0.96, green: 0.94, blue: 0.90)
    static let secondaryText = Color(red: 0.96, green: 0.94, blue: 0.90).opacity(0.55)
    static let tertiaryText = Color(red: 0.96, green: 0.94, blue: 0.90).opacity(0.32)

    // MARK: - Warm metal (fallback accent when artwork has no readable color)

    static let champagne = Color(red: 0.86, green: 0.74, blue: 0.52)
    static let champagneSoft = Color(red: 0.86, green: 0.74, blue: 0.52).opacity(0.55)

    // MARK: - Spacing

    static let screenPadding: CGFloat = 20
    static let shelfSpacing: CGFloat = 28
    static let sleeveSize: CGFloat = 148
    static let dockHeight: CGFloat = 56
    static let dockCorner: CGFloat = 22
    static let miniDiscSize: CGFloat = 44
    /// Outer chrome around the dock capsule.
    static let dockChromePadding: CGFloat = 8
    /// Total vertical space reserved by the floating dock (chrome + bar).
    static var dockBarHeight: CGFloat { dockHeight + dockChromePadding * 2 }

    // MARK: - Motion

    static let discSpring = Animation.spring(response: 0.58, dampingFraction: 0.84)
    static let dockSpring = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static let needleSpring = Animation.spring(response: 0.55, dampingFraction: 0.78)
}

/// Reliable device safe-area insets — GeometryReader often reports `.zero` under `ignoresSafeArea`.
@MainActor
enum WindowSafeArea {
    static var insets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })
            ?? scenes.first?.windows.first
        return window?.safeAreaInsets ?? .zero
    }

    static var top: CGFloat { max(insets.top, 47) }
    static var bottom: CGFloat { max(insets.bottom, 12) }
}

enum VinylHaptics {
    static func soft() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func rigid() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    static func heavy() {
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// Extracts a warm accent from album art; falls back to champagne.
enum ArtworkAccent {
    static func color(from image: UIImage?) -> Color {
        guard let image, let cgImage = image.cgImage else {
            return VinylTheme.champagne
        }

        let width = 8
        let height = 8
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return VinylTheme.champagne
        }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let data = context.data else { return VinylTheme.champagne }
        let pointer = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        var totalR: CGFloat = 0
        var totalG: CGFloat = 0
        var totalB: CGFloat = 0
        var count: CGFloat = 0

        for i in 0..<(width * height) {
            let offset = i * 4
            let r = CGFloat(pointer[offset]) / 255
            let g = CGFloat(pointer[offset + 1]) / 255
            let b = CGFloat(pointer[offset + 2]) / 255
            let brightness = (r + g + b) / 3
            // Skip near-black / near-white pixels so the accent stays warm and readable.
            guard brightness > 0.12, brightness < 0.88 else { continue }
            totalR += r
            totalG += g
            totalB += b
            count += 1
        }

        guard count > 0 else { return VinylTheme.champagne }

        var r = totalR / count
        var g = totalG / count
        var b = totalB / count

        // Bias toward warmth so acid/cool accents don't fight the black UI.
        r = min(r * 1.08 + 0.04, 1)
        g = min(g * 1.02 + 0.02, 1)
        b = min(b * 0.92, 1)

        return Color(red: r, green: g, blue: b)
    }
}
