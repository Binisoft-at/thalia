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

    /// v18: `ink` with "Kontrast erhöhen" (`highContrast`, from `@Environment(\.colorSchemeContrast)` at the call site):
    /// light mode 25 % darker, dark mode 25 % lighter – ≥ 7:1 on white and on the dark card (`GoalColorsTests`).
    /// Without it, exactly `ink(goal:)`.
    static func ink(goal key: String, highContrast: Bool) -> Color {
        guard highContrast else { return ink(goal: key) }
        let light: Color = Color(goalRGB: GoalColors.inkLight(goal: key, highContrast: true))
        let dark: Color = Color(goalRGB: GoalColors.inkDark(goal: key, highContrast: true))
        return Color.adaptive(light: light, dark: dark)
    }

    /// A full surface behind white text (a chosen chip, a filled key badge), without a gradient: 35 % black mixed
    /// in – white on it ≥ 5.0:1.
    static func fill(goal key: String) -> Color {
        Color(goalRGB: GoalColors.fill(goal: key))
    }

    /// A calm surface in a goal's colour (category head, chips, badges).
    static func soft(goal key: String) -> Color { color(goal: key).soft() }

    /// v18: status text and symbols in green ("erreicht", „Alles erfasst“) where the app's status assets are missing
    /// (the widgets): system green reaches only 2.2:1 on white – light #1E7D3A (5.2:1), dark #30D158.
    static var statusGreenText: Color {
        Color.adaptive(light: Color(red: 30.0 / 255.0, green: 125.0 / 255.0, blue: 58.0 / 255.0),
                       dark: Color(red: 48.0 / 255.0, green: 209.0 / 255.0, blue: 88.0 / 255.0))
    }

    /// v18: status text in red (a missed limit) for the same places – light #C62828, dark #FF6B60.
    static var statusRedText: Color {
        Color.adaptive(light: Color(red: 198.0 / 255.0, green: 40.0 / 255.0, blue: 40.0 / 255.0),
                       dark: Color(red: 255.0 / 255.0, green: 107.0 / 255.0, blue: 96.0 / 255.0))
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
