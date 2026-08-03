import SwiftUI
import UIKit

/// Waveform scrubber — cyan→purple bars with elapsed / remaining flanking times.
struct VinylProgressView: View {
    var currentTime: TimeInterval
    var duration: TimeInterval
    var isSeeking: Bool
    var seekPreview: TimeInterval
    var isPlaying: Bool = false
    var onSeek: ((TimeInterval) -> Void)?
    var onSeekEnded: ((TimeInterval) -> Void)?

    private let barCount = 48

    private var displayTime: TimeInterval {
        isSeeking ? seekPreview : currentTime
    }

    private var progress: Double {
        guard duration.isFinite, duration > 0 else { return 0 }
        return min(max(displayTime / duration, 0), 1)
    }

    private var remaining: TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        return max(duration - displayTime, 0)
    }

    private var remainingLabel: String {
        guard duration.isFinite, duration > 0 else { return "--:--" }
        return "-\(formatClock(remaining))"
    }

    private func formatClock(_ time: TimeInterval) -> String {
        let total = Int(max(time, 0).rounded())
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let heights = Self.barHeights(count: barCount)
                let barWidth = max((geo.size.width - CGFloat(barCount - 1) * 2.5) / CGFloat(barCount), 1.5)

                HStack(alignment: .center, spacing: 2.5) {
                    ForEach(0..<barCount, id: \.self) { index in
                        let t = Double(index) / Double(max(barCount - 1, 1))
                        RoundedRectangle(cornerRadius: barWidth / 2, style: .continuous)
                            .fill(barColor(at: t))
                            .frame(
                                width: barWidth,
                                height: geo.size.height * heights[index] * (isPlaying || isSeeking ? 1 : 0.72)
                            )
                            .opacity(t <= progress + 0.02 ? 1 : 0.28)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(scrubGesture(width: geo.size.width))
                .animation(isSeeking ? nil : .easeOut(duration: 0.2), value: progress)
                .animation(.easeInOut(duration: 0.35), value: isPlaying)
            }
            .frame(height: 36)
            .padding(.horizontal, 28)

            HStack {
                Text(DurationFormatter.string(from: displayTime))
                Spacer()
                Text(remainingLabel)
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(.white.opacity(isSeeking ? 0.85 : 0.45))
            .padding(.horizontal, 28)
            .animation(.easeOut(duration: 0.2), value: isSeeking)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Playback progress")
        .accessibilityValue("\(DurationFormatter.string(from: displayTime)) of \(DurationFormatter.string(from: duration))")
    }

    private func barColor(at t: Double) -> Color {
        // Teal → blue → purple, matching the reference visualizer.
        let cyan = Color(red: 0.35, green: 0.82, blue: 0.92)
        let blue = Color(red: 0.42, green: 0.52, blue: 0.98)
        let purple = Color(red: 0.62, green: 0.42, blue: 0.95)
        if t < 0.5 {
            return cyan.mix(with: blue, by: t * 2)
        }
        return blue.mix(with: purple, by: (t - 0.5) * 2)
    }

    private func scrubGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard duration.isFinite, duration > 0, width > 0 else { return }
                let fraction = min(max(value.location.x / width, 0), 1)
                onSeek?(fraction * duration)
            }
            .onEnded { value in
                guard duration.isFinite, duration > 0, width > 0 else { return }
                let fraction = min(max(value.location.x / width, 0), 1)
                onSeekEnded?(fraction * duration)
            }
    }

    /// Deterministic pseudo-random heights so the waveform is stable across renders.
    private static func barHeights(count: Int) -> [CGFloat] {
        (0..<count).map { index in
            let x = sin(Double(index) * 1.7) * 0.28
                + sin(Double(index) * 0.55 + 1.2) * 0.22
                + sin(Double(index) * 3.1 + 0.4) * 0.12
            return CGFloat(0.28 + abs(x) * 0.9).clamped(to: 0.22...1)
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

private extension Color {
    func mix(with other: Color, by amount: Double) -> Color {
        let t = min(max(amount, 0), 1)
        let a = UIColor(self)
        let b = UIColor(other)
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        a.getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
        b.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return Color(
            red: ar + (br - ar) * t,
            green: ag + (bg - ag) * t,
            blue: ab + (bb - ab) * t,
            opacity: aa + (ba - aa) * t
        )
    }
}

#Preview {
    VinylProgressView(
        currentTime: 170,
        duration: 230,
        isSeeking: false,
        seekPreview: 0,
        isPlaying: true
    )
    .padding()
    .background(Color.black)
}
