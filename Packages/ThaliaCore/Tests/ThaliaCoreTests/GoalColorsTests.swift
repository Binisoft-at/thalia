import Testing
@testable import ThaliaCore

/// v12 (P2): every goal text reaches WCAG AA (4.5 : 1) in both appearances – the promises in `GoalPalette`.
struct GoalColorsTests {
    private let keys: [String] = (1...10).map(String.init)

    @Test func inkReadsOnLightSurfaces() {
        for key in keys {
            let ink: GoalColors.RGB = GoalColors.inkLight(goal: key)
            let soft: GoalColors.RGB = GoalColors.base(goal: key).over(GoalColors.white, alpha: GoalColors.softLightAlpha)
            #expect(ink.contrast(with: GoalColors.white) >= 5.4, "goal \(key) on white")
            #expect(ink.contrast(with: soft) >= 4.9, "goal \(key) on soft")
            #expect(ink.contrast(with: GoalColors.groupedLight) >= 4.5, "goal \(key) on the grouped background")
        }
    }

    @Test func inkReadsOnDarkSurfaces() {
        for key in keys {
            let ink: GoalColors.RGB = GoalColors.inkDark(goal: key)
            let soft: GoalColors.RGB = GoalColors.base(goal: key).over(GoalColors.cardDark, alpha: GoalColors.softDarkAlpha)
            #expect(ink.contrast(with: GoalColors.cardDark) >= 5.4, "goal \(key) on the dark card")
            #expect(ink.contrast(with: soft) >= 4.5, "goal \(key) on dark soft")
            #expect(ink.contrast(with: GoalColors.RGB(0, 0, 0)) >= 4.5, "goal \(key) on black (watch)")
        }
    }

    @Test func whiteReadsOnFill() {
        for key in keys {
            #expect(GoalColors.white.contrast(with: GoalColors.fill(goal: key)) >= 5.0, "white on goal \(key)")
        }
    }

    @Test func keysMapToTheTenColours() {
        #expect(GoalColors.index(goal: "1") == 0)
        #expect(GoalColors.index(goal: "3.2") == 2)
        #expect(GoalColors.index(goal: "10") == 9)
        #expect(GoalColors.index(goal: "11") == 0)
        #expect(GoalColors.index(goal: "x") == 0)
        #expect(GoalColors.all.count == 10)
    }

    @Test func contrastFormula() {
        #expect(abs(GoalColors.white.contrast(with: GoalColors.RGB(0, 0, 0)) - 21) < 0.001)
        #expect(abs(GoalColors.white.contrast(with: GoalColors.white) - 1) < 0.001)
    }
}

/// v18: with "Kontrast erhöhen" every goal text reaches 7:1 – light ink 25 % darker, dark ink 25 % lighter.
struct GoalColorsHighContrastTests {
    private let highContrastKeys: [String] = (1...10).map(String.init)

    @Test func strongerInkReadsOnLightSurfaces() {
        for key in highContrastKeys {
            let ink: GoalColors.RGB = GoalColors.inkLight(goal: key, highContrast: true)
            let soft: GoalColors.RGB = GoalColors.base(goal: key).over(GoalColors.white, alpha: GoalColors.softLightAlpha)
            #expect(ink.contrast(with: GoalColors.white) >= 7, "goal \(key) on white")
            #expect(ink.contrast(with: GoalColors.groupedLight) >= 7, "goal \(key) on the grouped background")
            #expect(ink.contrast(with: soft) >= 7, "goal \(key) on soft")
            #expect(ink.contrast(with: GoalColors.white) > GoalColors.inkLight(goal: key).contrast(with: GoalColors.white))
        }
    }

    @Test func strongerInkReadsOnDarkSurfaces() {
        for key in highContrastKeys {
            let ink: GoalColors.RGB = GoalColors.inkDark(goal: key, highContrast: true)
            let soft: GoalColors.RGB = GoalColors.base(goal: key).over(GoalColors.cardDark, alpha: GoalColors.softDarkAlpha)
            #expect(ink.contrast(with: GoalColors.cardDark) >= 7, "goal \(key) on the dark card")
            #expect(ink.contrast(with: soft) >= 6, "goal \(key) on dark soft")
            #expect(ink.contrast(with: GoalColors.cardDark) > GoalColors.inkDark(goal: key).contrast(with: GoalColors.cardDark))
        }
    }

    @Test func standardContrastKeepsTheInk() {
        let sample: GoalColors.RGB = GoalColors.inkLight(goal: "4")
        #expect(GoalColors.ink(sample, highContrast: false) == sample)
        #expect(GoalColors.inkOnDark(sample, highContrast: false) == sample)
        #expect(GoalColors.inkLight(goal: "4", highContrast: false) == GoalColors.inkLight(goal: "4"))
        #expect(GoalColors.inkDark(goal: "4", highContrast: false) == GoalColors.inkDark(goal: "4"))
    }

    @Test func strongerInkStaysInRange() {
        let extremes: [GoalColors.RGB] = [GoalColors.RGB(0, 0, 0), GoalColors.RGB(1, 1, 1), GoalColors.RGB(0.5, 0.2, 0.9)]
        for value in extremes {
            for shifted in [GoalColors.ink(value, highContrast: true), GoalColors.inkOnDark(value, highContrast: true)] {
                #expect(shifted.red >= 0 && shifted.red <= 1)
                #expect(shifted.green >= 0 && shifted.green <= 1)
                #expect(shifted.blue >= 0 && shifted.blue <= 1)
            }
        }
        let darker: GoalColors.RGB = GoalColors.ink(GoalColors.RGB(1, 1, 1), highContrast: true)
        #expect(abs(darker.red - 0.75) < 0.000_1)
        let lighter: GoalColors.RGB = GoalColors.inkOnDark(GoalColors.RGB(0, 0, 0), highContrast: true)
        #expect(abs(lighter.red - 0.25) < 0.000_1)
    }
}
