import Foundation

/// v12 (DESIGN-v12 §2, P2): the ten goal colours as sRGB numbers and the mixes behind `GoalPalette.ink`, `fill` and
/// `soft` – kept here (Foundation only) so a Linux test checks the contrast promises with the WCAG 2.x formula.
/// The apps and widgets turn these numbers into SwiftUI colours (`Shared/GoalPalette.swift`).
public enum GoalColors {
    /// A colour as gamma-encoded sRGB components, 0…1.
    public struct RGB: Equatable, Sendable {
        public let red: Double
        public let green: Double
        public let blue: Double

        public init(_ red: Double, _ green: Double, _ blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// `amount` of black mixed in (0.38 → each component × 0.62).
        public func darkened(_ amount: Double) -> RGB {
            RGB(red * (1 - amount), green * (1 - amount), blue * (1 - amount))
        }

        /// `amount` of white mixed in (0.3 → each component × 0.7 + 0.3).
        public func lightened(_ amount: Double) -> RGB {
            RGB(red * (1 - amount) + amount, green * (1 - amount) + amount, blue * (1 - amount) + amount)
        }

        /// This colour at `alpha` over `background`, blended per component as the system composites.
        public func over(_ background: RGB, alpha: Double) -> RGB {
            RGB(red * alpha + background.red * (1 - alpha),
                green * alpha + background.green * (1 - alpha),
                blue * alpha + background.blue * (1 - alpha))
        }

        /// WCAG relative luminance.
        public var luminance: Double {
            func linear(_ value: Double) -> Double {
                value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        /// WCAG contrast ratio, 1…21.
        public func contrast(with other: RGB) -> Double {
            let first: Double = luminance
            let second: Double = other.luminance
            return (max(first, second) + 0.05) / (min(first, second) + 0.05)
        }
    }

    /// The ten goal colours: coral, violet, teal, indigo, amber, pink, slate, green, orange, raspberry.
    public static let all: [RGB] = [
        RGB(0.93, 0.42, 0.33),
        RGB(0.55, 0.38, 0.86),
        RGB(0.05, 0.55, 0.60),
        RGB(0.30, 0.36, 0.80),
        RGB(0.88, 0.62, 0.12),
        RGB(0.90, 0.36, 0.58),
        RGB(0.36, 0.52, 0.62),
        RGB(0.20, 0.62, 0.36),
        RGB(0.95, 0.50, 0.18),
        RGB(0.76, 0.28, 0.44),
    ]

    /// Black mixed into `ink` in light mode, white mixed into `ink` in dark mode, black mixed into `fill`.
    public static let inkDarkening: Double = 0.38
    public static let inkLightening: Double = 0.30
    public static let fillDarkening: Double = 0.35
    /// `soft`: the goal colour at 12 % (light) and 22 % (dark) over the surface.
    public static let softLightAlpha: Double = 0.12
    public static let softDarkAlpha: Double = 0.22

    /// The surfaces the promises are made for: white, the grouped background (#F2F2F7), the dark card (#1C1C1E).
    public static let white: RGB = RGB(1, 1, 1)
    public static let groupedLight: RGB = RGB(242 / 255, 242 / 255, 247 / 255)
    public static let cardDark: RGB = RGB(28 / 255, 28 / 255, 30 / 255)

    /// "1.1" → 0, "10" → 9 (category keys work, too).
    public static func index(goal key: String) -> Int {
        let number: Int = Int(key.split(separator: ".").first.map(String.init) ?? key) ?? 1
        return (max(1, number) - 1) % all.count
    }

    public static func base(goal key: String) -> RGB { all[index(goal: key)] }
    public static func inkLight(goal key: String) -> RGB { base(goal: key).darkened(inkDarkening) }
    public static func inkDark(goal key: String) -> RGB { base(goal: key).lightened(inkLightening) }
    public static func fill(goal key: String) -> RGB { base(goal: key).darkened(fillDarkening) }

    // MARK: v18 – "Kontrast erhöhen"

    /// How much stronger the ink gets with "Kontrast erhöhen": 25 % more black in light mode, 25 % more white in dark
    /// mode – ≥ 7:1 on white and on the dark card (`GoalColorsTests`).
    public static let highContrastShift: Double = 0.25

    /// Light mode: the ink 25 % darker with "Kontrast erhöhen", else unchanged. Components stay in 0…1.
    public static func ink(_ rgb: RGB, highContrast: Bool) -> RGB {
        guard highContrast else { return rgb }
        return clamped(rgb.darkened(highContrastShift))
    }

    /// Dark mode: the ink 25 % lighter with "Kontrast erhöhen" (darker would lose contrast on a dark card), else
    /// unchanged. Components stay in 0…1.
    public static func inkOnDark(_ rgb: RGB, highContrast: Bool) -> RGB {
        guard highContrast else { return rgb }
        return clamped(rgb.lightened(highContrastShift))
    }

    /// `inkLight(goal:)` and `inkDark(goal:)`, stronger with "Kontrast erhöhen".
    public static func inkLight(goal key: String, highContrast: Bool) -> RGB {
        ink(inkLight(goal: key), highContrast: highContrast)
    }

    public static func inkDark(goal key: String, highContrast: Bool) -> RGB {
        inkOnDark(inkDark(goal: key), highContrast: highContrast)
    }

    /// Each component limited to 0…1.
    static func clamped(_ rgb: RGB) -> RGB {
        RGB(min(1, max(0, rgb.red)), min(1, max(0, rgb.green)), min(1, max(0, rgb.blue)))
    }
}
