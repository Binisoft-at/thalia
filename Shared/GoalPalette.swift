import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// v4 design: every annual goal has its own colour, used for chips, category heads, goal tiles
// and bars – so a category is recognisable at a glance, in the app, the PDF and the widgets (R83).
// Compiled into the apps and both widget extensions: SwiftUI (plus UIKit/AppKit for two colours per appearance).
// v12 (docs/DESIGN-v12.md §2): `color` for rings, bars, dots and lines; `ink` for text and symbols in a goal's
// colour, `fill` behind white text, `soft` for a calm surface – so every goal text reaches 4.5:1 in both modes.

enum GoalPalette {
    /// The ten goal colours as sRGB values – mixed numerically for `ink` and `fill` (`Color.mix` mixes perceptually
    /// and would give other values than the contrast check).
    static let rgb: [(Double, Double, Double)] = [
        (0.93, 0.42, 0.33),  // 1 – coral
        (0.55, 0.38, 0.86),  // 2 – violet
        (0.05, 0.55, 0.60),  // 3 – teal
        (0.30, 0.36, 0.80),  // 4 – indigo
        (0.88, 0.62, 0.12),  // 5 – amber
        (0.90, 0.36, 0.58),  // 6 – pink
        (0.36, 0.52, 0.62),  // 7 – slate
        (0.20, 0.62, 0.36),  // 8 – green
        (0.95, 0.50, 0.18),  // 9 – orange
        (0.76, 0.28, 0.44),  // 10 – raspberry
    ]

    static let colors: [Color] = rgb.map { Color(red: $0.0, green: $0.1, blue: $0.2) }

    /// "1.1" → 0, "10" → 9 (category keys work, too).
    private static func index(goal key: String) -> Int {
        let number = Int(key.split(separator: ".").first.map(String.init) ?? key) ?? 1
        return (max(1, number) - 1) % rgb.count
    }

    static func color(goal key: String) -> Color {
        colors[index(goal: key)]
    }

    /// The colour of a category is its goal's colour.
    static func color(category key: String) -> Color { color(goal: key) }

    /// Text and symbols in a goal's colour: light mode 38 % black mixed in, dark mode 30 % white –
    /// ≥ 5.4:1 on white and ≥ 4.9:1 on `soft`; dark ≥ 5.5:1 on the card (#1C1C1E) and ≥ 4.5:1 on `soft`.
    static func ink(goal key: String) -> Color {
        let value = rgb[index(goal: key)]
        let light = Color(red: value.0 * 0.62, green: value.1 * 0.62, blue: value.2 * 0.62)
        let dark = Color(red: value.0 * 0.7 + 0.3, green: value.1 * 0.7 + 0.3, blue: value.2 * 0.7 + 0.3)
        return Color.adaptive(light: light, dark: dark)
    }

    /// A full surface behind white text (a chosen chip, a filled key badge), without a gradient: 35 % black mixed
    /// in – white on it ≥ 5.0:1.
    static func fill(goal key: String) -> Color {
        let value = rgb[index(goal: key)]
        return Color(red: value.0 * 0.65, green: value.1 * 0.65, blue: value.2 * 0.65)
    }

    /// A calm surface in a goal's colour (category head, chips, badges).
    static func soft(goal key: String) -> Color { color(goal: key).soft() }

    /// A two-tone gradient in a goal's colour – v12: only for the PDF and share images, never in the app's content.
    static func gradient(goal key: String) -> LinearGradient {
        let base = color(goal: key)
        let deeper = base.mix(with: .black, by: 0.18)
        return LinearGradient(colors: [base, deeper], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension Color {
    /// Two colours, one per appearance, without an asset: iOS `UIColor(dynamicProvider:)`, Mac
    /// `NSColor(name:dynamicProvider:)`; the watch is always dark.
    static func adaptive(light: Color, dark: Color) -> Color {
        #if os(iOS)
        return Color(uiColor: UIColor { traits in
            let chosen: Color = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(chosen).resolvedColor(with: traits)
        })
        #elseif os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark: Bool = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(isDark ? dark : light)
        })
        #else
        return dark
        #endif
    }

    /// A soft surface in this colour (pills, heads, tiles): 12 % in light mode, 22 % in dark mode.
    func soft() -> Color {
        Color.adaptive(light: opacity(0.12), dark: opacity(0.22))
    }
}
