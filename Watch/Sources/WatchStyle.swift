import SwiftUI

/// v18: the watch's sizes – a 44-pt touch target for every row control, one corner radius for banners and cards.
enum WatchTokens {
    static let rowHeight: CGFloat = 44
    static let corner: CGFloat = 12
    /// v19: text on a filled gold control – Thalia's navy #17213B (white on #F1CD79 would be 1.5:1). The watch always
    /// uses the accent's bright gold (CI run 90: the light #8A5A00 read dim on black).
    static let onAccent = Color(red: 0x17 / 255, green: 0x21 / 255, blue: 0x3B / 255)
}

/// v18: the day's ring on the hero – a port of the iPhone's ProgressRing: the track in the tint at 20 %, the arc
/// lighter at its start and full at its end, the number in the middle. Always-On: no gradient, half the light.
struct WatchRing: View {
    /// 0…1; clamped.
    let progress: Double
    /// "62", "7,5" or "–".
    let label: String
    var lineWidth: CGFloat = 9
    var tint: Color = Color.accentColor
    /// "%" or "Tag" under the number; nil shows the number alone.
    var caption: String? = nil

    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clamped: Double { min(1, max(0, progress.isFinite ? progress : 0)) }

    /// The arc's colour: a gradient over the filled part; Always-On a plain tint (no bright start, less burn-in).
    private var arcStyle: AnyShapeStyle {
        if dimmed { return AnyShapeStyle(tint) }
        let start: Color = tint.mix(with: .white, by: 0.28)
        let gradient = AngularGradient(colors: [start, tint], center: .center,
                                       startAngle: .degrees(0), endAngle: .degrees(max(1, 360 * clamped)))
        return AnyShapeStyle(gradient)
    }

    private var ringAnimation: Animation? {
        (reduceMotion || dimmed) ? nil : Animation.spring(duration: 0.5)
    }

    var body: some View {
        let value: Double = clamped
        ZStack {
            Circle()
                .stroke(tint.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(value))
                .stroke(arcStyle, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            WatchRingCenter(label: label, caption: caption)
                .padding(lineWidth + 2)
        }
        .opacity(dimmed ? 0.5 : 1)
        .animation(ringAnimation, value: value)
    }
}

/// The number in the ring and its unit below.
private struct WatchRingCenter: View {
    let label: String
    let caption: String?

    var body: some View {
        VStack(spacing: 0) {
            Text(label)
                .font(.title2.bold().monospacedDigit())
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let caption {
                // Kv12: one line that shrinks a little – "Woche" in the 64-pt week ring was cut to "Woc…".
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
    }
}

/// v18: a small ring for a category row – how much of today's due items has an entry.
struct WatchMiniRing: View {
    /// 0…1; clamped.
    let progress: Double
    var tint: Color = Color.accentColor
    var size: CGFloat = 20
    var lineWidth: CGFloat = 3

    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let value: Double = min(1, max(0, progress.isFinite ? progress : 0))
        ZStack {
            Circle()
                .stroke(tint.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(value))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityHidden(true)
    }
}

extension View {
    /// v18 Double Tap (Series 9+, Ultra 2): this control runs on a double tap of thumb and finger – only while `isOn`,
    /// so each screen has exactly one.
    @ViewBuilder
    func watchPrimaryAction(_ isOn: Bool) -> some View {
        if isOn {
            self.handGestureShortcut(.primaryAction)
        } else {
            self
        }
    }
}
