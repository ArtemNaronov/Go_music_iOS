import SwiftUI

/// Tonearm overlaid on the disc stage.
///
/// - Fixed arm length: stylus rides a true arc (outer groove → label) as progress advances.
/// - Cue: arm stays at the current angle; needle lifts / drops in place — never parks off-screen.
struct TonearmView: View {
    var progress: Double
    var isNeedleDown: Bool
    var discDiameter: CGFloat

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    private var layout: TonearmLayout {
        TonearmLayout(discDiameter: max(discDiameter, 1))
    }

    var body: some View {
        let layout = self.layout
        let overflow = discDiameter * 0.08
        let length = layout.armLength
        let angle = layout.playingAngle(progress: clampedProgress)

        ZStack(alignment: .topLeading) {
            Color.clear

            pivotBase
                .position(layout.pivot)

            armBody(length: length)
                .frame(width: length, height: 22, alignment: .leading)
                .rotationEffect(angle, anchor: .leading)
                .offset(
                    x: layout.pivot.x,
                    y: layout.pivot.y - 11
                )
                // Cue lift — tip rises above the platter without swinging away.
                .offset(y: isNeedleDown ? 0 : -16)
        }
        .frame(width: layout.discDiameter, height: layout.discDiameter)
        .padding(overflow)
        .frame(
            width: layout.discDiameter + overflow * 2,
            height: layout.discDiameter + overflow * 2
        )
        .animation(
            .spring(response: 0.5, dampingFraction: 0.84),
            value: isNeedleDown
        )
        .animation(nil, value: clampedProgress)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pivotBase: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.55), Color(white: 0.22)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 28, height: 28)
                .shadow(color: .black.opacity(0.4), radius: 3, y: 1)

            Circle()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                .frame(width: 28, height: 28)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.55), Color(white: 0.22)],
                        center: .center,
                        startRadius: 0,
                        endRadius: 6
                    )
                )
                .frame(width: 10, height: 10)
        }
    }

    private func armBody(length: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            TonearmShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(white: 0.75),
                            Color(white: 0.38),
                            Color(white: 0.58)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: max(length - 10, 1), height: 11)
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)

            // Headshell + stylus — stylus extends when cued down.
            Capsule()
                .fill(Color(white: 0.28))
                .frame(width: 18, height: 9)
                .overlay(alignment: .bottom) {
                    Capsule()
                        .fill(Color(red: 0.75, green: 0.18, blue: 0.16))
                        .frame(width: 2.4, height: isNeedleDown ? 8 : 3)
                        .offset(y: isNeedleDown ? 6 : 0)
                }
                .offset(x: length - 18)
        }
        .frame(width: length, height: 22, alignment: .leading)
        .opacity(isNeedleDown ? 1 : 0.9)
    }
}

// MARK: - Geometry

private struct TonearmLayout {
    let discDiameter: CGFloat

    private let outerGrooveFactor: CGFloat = 0.90
    private let innerGrooveFactor: CGFloat = 0.42

    var center: CGPoint {
        CGPoint(x: discDiameter / 2, y: discDiameter / 2)
    }

    var radius: CGFloat { discDiameter / 2 }

    /// Outside the top-trailing rim.
    var pivot: CGPoint {
        CGPoint(
            x: center.x + radius * 1.02,
            y: center.y - radius * 0.72
        )
    }

    /// Fixed length that can reach both the outer groove and the label.
    var armLength: CGFloat {
        let D = hypot(center.x - pivot.x, center.y - pivot.y)
        let innerR = radius * innerGrooveFactor
        let outerR = radius * outerGrooveFactor
        let minL = max(abs(D - innerR), abs(D - outerR)) + radius * 0.04
        let maxL = min(D + innerR, D + outerR) - radius * 0.04
        // Prefer a longer arm for a clearer outer→inner sweep.
        return minL + (maxL - minL) * 0.35
    }

    func playingAngle(progress: Double) -> Angle {
        let t = min(max(progress, 0), 1)
        let grooveR = radius * (outerGrooveFactor + (innerGrooveFactor - outerGrooveFactor) * t)
        return angleForGrooveRadius(grooveR)
    }

    /// Intersection of arm circle (pivot, armLength) with groove circle (center, grooveR).
    private func angleForGrooveRadius(_ grooveR: CGFloat) -> Angle {
        let dx = center.x - pivot.x
        let dy = center.y - pivot.y
        let D = hypot(dx, dy)
        let L = armLength
        guard D > 0.001, L > 0.001 else {
            return .radians(atan2(Double(dy), Double(dx)))
        }

        let cosAlpha = (L * L + D * D - grooveR * grooveR) / (2 * L * D)
        let alpha = acos(min(max(Double(cosAlpha), -1), 1))
        let base = atan2(Double(dy), Double(dx))

        let a1 = base + alpha
        let a2 = base - alpha
        let tip1 = tip(at: a1, length: L)
        let tip2 = tip(at: a2, length: L)

        // Prefer the tip lower on the platter (playing surface).
        let chosen = tip1.y >= tip2.y ? a1 : a2
        return .radians(chosen)
    }

    private func tip(at radians: Double, length: CGFloat) -> CGPoint {
        CGPoint(
            x: pivot.x + length * CGFloat(cos(radians)),
            y: pivot.y + length * CGFloat(sin(radians))
        )
    }
}

private struct TonearmShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        path.move(to: CGPoint(x: rect.minX, y: midY - 2.8))
        path.addLine(to: CGPoint(x: rect.maxX - 14, y: midY - 2))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: midY),
            control: CGPoint(x: rect.maxX - 5, y: midY - 3)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - 14, y: midY + 2),
            control: CGPoint(x: rect.maxX - 5, y: midY + 3)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: midY + 2.8))
        path.closeSubpath()
        return path
    }
}

#Preview("Needle cue + arc") {
    ZStack {
        Color.black
        Circle()
            .fill(Color(white: 0.08))
            .overlay {
                Circle()
                    .strokeBorder(Color.orange.opacity(0.45), lineWidth: 1)
                    .padding(300 * 0.32)
            }
            .frame(width: 300, height: 300)

        TonearmView(progress: 0.35, isNeedleDown: true, discDiameter: 300)
    }
}
