import SwiftUI

/// Physical vinyl platter: groove texture via Canvas, album label at center.
/// Scrub only commits when the finger moves tangentially around the spindle —
/// mostly vertical/horizontal linear drags fall through for album eject / navigation.
struct VinylDiskView: View {
    let coverImage: UIImage?
    let coverToken: Int
    var rotation: Angle
    var isScrubbing: Bool
    var namespace: Namespace.ID?
    var onAngularScrub: ((Angle) -> Void)?
    var onScrubEnded: (() -> Void)?
    var onCenterTap: (() -> Void)?
    var onCenterDoubleTap: (() -> Void)?
    /// Fired when scrub becomes active / inactive so parent can suppress navigation.
    var onScrubSessionChanged: ((Bool) -> Void)?
    /// Mostly-vertical fling on the grooves — album eject (does not scrub).
    var onVerticalEject: ((Bool) -> Void)?

    @State private var lastDragAngle: Angle?
    @State private var discDiameter: CGFloat = 300
    @State private var scrubArmed = false
    @State private var accumulatedAngularDegrees: Double = 0
    @State private var linearTravel: CGFloat = 0
    @State private var lastLocation: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)

            ZStack {
                discBody(diameter: side)
                    .rotationEffect(rotation)
                    .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                    .shadow(color: .black.opacity(0.28), radius: isScrubbing ? 10 : 20, y: isScrubbing ? 6 : 10)
                    .scaleEffect(isScrubbing ? 0.985 : 1)
                    .animation(.spring(response: 0.38, dampingFraction: 0.82), value: isScrubbing)

                AlbumCenterView(
                    coverImage: coverImage,
                    coverToken: coverToken,
                    size: side * 0.36,
                    namespace: namespace
                )
                .rotationEffect(rotation)
                .contentShape(Circle())
                .onTapGesture(count: 2) {
                    onCenterDoubleTap?()
                }
                .onTapGesture(count: 1) {
                    onCenterTap?()
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .gesture(scrubGesture(in: CGSize(width: side, height: side)))
            .onAppear { discDiameter = side }
            .onChange(of: side) { _, newValue in
                discDiameter = newValue
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Vinyl record")
            .accessibilityHint("Tap center to play or pause. Double tap to like. Drag around the disc to scrub.")
            .accessibilityAddTraits(.isButton)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func discBody(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.12, green: 0.11, blue: 0.11),
                            Color(red: 0.03, green: 0.03, blue: 0.035)
                        ],
                        center: UnitPoint(x: 0.35, y: 0.3),
                        startRadius: diameter * 0.05,
                        endRadius: diameter * 0.55
                    )
                )

            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = min(size.width, size.height) / 2
                let inner = outer * 0.38
                let grooveCount = 52

                for index in 0..<grooveCount {
                    let t = CGFloat(index) / CGFloat(grooveCount - 1)
                    let radius = inner + (outer - inner - 3) * t
                    var path = Path()
                    path.addEllipse(in: CGRect(
                        x: center.x - radius,
                        y: center.y - radius,
                        width: radius * 2,
                        height: radius * 2
                    ))
                    let alpha = 0.045 + Double(t) * 0.07
                    context.stroke(
                        path,
                        with: .color(.white.opacity(alpha)),
                        lineWidth: index.isMultiple(of: 7) ? 1.1 : 0.55
                    )
                }

                var glint = Path()
                glint.addArc(
                    center: center,
                    radius: outer * 0.72,
                    startAngle: .degrees(-40),
                    endAngle: .degrees(28),
                    clockwise: false
                )
                context.stroke(
                    glint,
                    with: .linearGradient(
                        Gradient(colors: [
                            .clear,
                            .white.opacity(0.16),
                            .clear
                        ]),
                        startPoint: CGPoint(x: center.x - outer * 0.4, y: center.y - outer * 0.35),
                        endPoint: CGPoint(x: center.x + outer * 0.35, y: center.y + outer * 0.2)
                    ),
                    style: StrokeStyle(lineWidth: outer * 0.18, lineCap: .round)
                )
            }
            .clipShape(Circle())

            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.22),
                            Color.white.opacity(0.04),
                            Color.black.opacity(0.35)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )

            Circle()
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                .padding(diameter * 0.175)
        }
    }

    private func scrubGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let startRadius = hypot(
                    value.startLocation.x - center.x,
                    value.startLocation.y - center.y
                )
                let labelRadius = size.width * 0.20
                let outerRadius = size.width * 0.5

                // Center label is for tap; edge beyond disc is for navigation.
                guard startRadius > labelRadius, startRadius < outerRadius * 0.98 else {
                    return
                }

                if let lastLocation {
                    linearTravel += hypot(
                        value.location.x - lastLocation.x,
                        value.location.y - lastLocation.y
                    )
                }
                lastLocation = value.location

                let angle = Self.angle(from: center, to: value.location)
                if let lastDragAngle {
                    var delta = angle - lastDragAngle
                    while delta.degrees > 180 { delta -= .degrees(360) }
                    while delta.degrees < -180 { delta += .degrees(360) }
                    accumulatedAngularDegrees += abs(delta.degrees)

                    if !scrubArmed {
                        // Arm scrub only when motion is clearly tangential around the spindle.
                        let angularDominance = accumulatedAngularDegrees > 14
                            && accumulatedAngularDegrees > Double(linearTravel) * 0.12
                        let mostlyLinearVertical =
                            abs(value.translation.height) > abs(value.translation.width) * 1.35
                            && abs(value.translation.height) > 28
                            && accumulatedAngularDegrees < 10

                        if mostlyLinearVertical {
                            // Let parent handle album eject — do not steal the gesture.
                            return
                        }

                        if angularDominance {
                            scrubArmed = true
                            onScrubSessionChanged?(true)
                        }
                    }

                    if scrubArmed {
                        onAngularScrub?(delta)
                    }
                }
                lastDragAngle = angle
            }
            .onEnded { value in
                let wasScrubbing = scrubArmed
                let mostlyLinearVertical =
                    abs(value.translation.height) > abs(value.translation.width) * 1.35
                    && abs(value.translation.height) > 90
                    && accumulatedAngularDegrees < 16

                lastDragAngle = nil
                lastLocation = nil
                scrubArmed = false
                let angularSnapshot = accumulatedAngularDegrees
                accumulatedAngularDegrees = 0
                linearTravel = 0

                if wasScrubbing {
                    onScrubSessionChanged?(false)
                    onScrubEnded?()
                } else if mostlyLinearVertical, angularSnapshot < 16 {
                    onVerticalEject?(value.translation.height < 0)
                }
            }
    }

    private static func angle(from center: CGPoint, to point: CGPoint) -> Angle {
        let dx = point.x - center.x
        let dy = point.y - center.y
        return .radians(atan2(dy, dx))
    }
}

#Preview {
    VinylDiskView(
        coverImage: nil,
        coverToken: 0,
        rotation: .degrees(24),
        isScrubbing: false
    )
    .padding(40)
    .background(Color.black)
}
