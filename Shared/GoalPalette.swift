import SwiftUI
import ThaliaCore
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
    /// The ten goal colours – the numbers live in ThaliaCore (`GoalColors`), where a Linux test checks the contrast.
    static let colors: [Color] = GoalColors.all.map(Color.init(goalRGB:))

    static func color(goal key: String) -> Color {
        colors[GoalColors.index(goal: key)]
    }

    /// The colour of a category is its goal's colour.
    static func color(category key: String) -> Color { color(goal: key) }

    /// Text and symbols in a goal's colour: light mode 38 % black mixed in, dark mode 30 % white –
    /// ≥ 5.4:1 on white and ≥ 4.9:1 on `soft`; dark ≥ 5.4:1 on the card (#1C1C1E) and ≥ 4.5:1 on `soft`
    /// (`GoalColorsTests`).
    static func ink(goal key: String) -> Color {
        Color.adaptive(light: Color(goalRGB: GoalColors.inkLight(goal: key)), dark: Color(goalRGB: GoalColors.inkDark(goal: key)))
    }

    /// A full surface behind white text (a chosen chip, a filled key badge), without a gradient: 35 % black mixed
    /// in – white on it ≥ 5.0:1.
    static func fill(goal key: String) -> Color {
        Color(goalRGB: GoalColors.fill(goal: key))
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
    /// A colour from ThaliaCore's sRGB numbers.
    init(goalRGB value: GoalColors.RGB) {
        self.init(red: value.red, green: value.green, blue: value.blue)
    }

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
