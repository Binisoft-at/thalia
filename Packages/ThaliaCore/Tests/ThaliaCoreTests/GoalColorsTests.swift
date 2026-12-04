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
