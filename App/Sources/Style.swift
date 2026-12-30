import SwiftUI
import BinisoftKit
import ThaliaCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// v12 design system (docs/DESIGN-v12.md §2): calm, clear, built the same everywhere. Colour only with a meaning –
// goal colour = goal/category, status colour = status (`StatusTint`), accent = action/selection, all else neutral.
// The goal colours themselves (and `Color.adaptive`, `Color.soft()`) live in Shared/GoalPalette.swift – the
// widgets and the watch compile them too (R83).
//
// v18 rules:
// - In Kopf- und Fußzeilen nie hierarchisches .secondary – Color.textSecondary.
//   (In a List `header:`/`footer:` the system already dims, so `.secondary` there compounds to 1.7:1.)
// - Ein ⋯ pro Bildschirm, immer ganz außen.
// - Small text through `Font.thaliaCaption`, `.thaliaCaption2`, `.thaliaFootnote` (11 pt on the Mac, never 10).
// - Animations from button actions through `withMotion { … }`, so "Bewegung reduzieren" is respected there too.

// MARK: Spacing and radii – a 4-pt grid, radii always `style: .continuous`

/// Spacing on a 4-pt grid.
enum Space {
    /// Only inside badges and pills.
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    /// Inside rows, symbol ↔ text.
    static let s: CGFloat = 8
    /// Rows in cards, the padding of tiles.
    static let m: CGFloat = 12
    /// The padding of cards, the screen edge, the gap between cards.
    static let l: CGFloat = 16
    /// Between sections without a head.
    static let xl: CGFloat = 24
    /// Empty states.
    static let xxl: CGFloat = 32
}

/// The three corner radii (pills, badges and buttons are capsules).
enum Radius {
    /// Week cells, small bars.
    static let cell: CGFloat = 6
    /// Mark buttons, tiles, chips, fields.
    static let control: CGFloat = 10
    /// Cards, the hero, the category head.
    static let card: CGFloat = 16
}

// MARK: Type roles – text styles only (Dynamic Type), nothing below 11 pt (caption2)

extension Font {
    /// v18: the small text styles – on the Mac `.caption`, `.caption2` and `.footnote` are all 10 pt, so there they
    /// step up to `.subheadline` (11 pt). iPhone and iPad keep the system sizes.
    static var thaliaCaption: Font {
        #if os(macOS)
        return .subheadline
        #else
        return .caption
        #endif
    }

    /// v18: `.caption2`, on the Mac 11 pt (`.subheadline`).
    static var thaliaCaption2: Font {
        #if os(macOS)
        return .subheadline
        #else
        return .caption2
        #endif
    }

    /// v18: `.footnote`, on the Mac 11 pt (`.subheadline`).
    static var thaliaFootnote: Font {
        #if os(macOS)
        return .subheadline
        #else
        return .footnote
        #endif
    }

    /// The big number of a hero ("7,8").
    static var metricHero: Font { .system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit() }
    /// The value of a tile ("11 PH").
    static var metricValue: Font { .system(.title3, design: .rounded, weight: .semibold).monospacedDigit() }
    /// A number in a row or a head ("3 von 4", "75 %").
    static var metricInline: Font { .system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit() }
    /// Titles of cards, the hero and heads.
    static var cardTitle: Font { .headline }
    /// A section head.
    static var sectionTitle: Font { .subheadline.weight(.semibold) }
    /// A row's title (`.weight(.medium)` for items).
    static var rowTitle: Font { .body }
    /// A second line, text in cards.
    static var rowDetail: Font { .subheadline }
    /// Dates, amounts, "1 von 10".
    static var rowMeta: Font { Font.thaliaCaption }
    /// Footnotes, legends, axes.
    static var hint: Font { Font.thaliaFootnote }
    /// Pills, chips, weekday abbreviations.
    static var badgeLabel: Font { Font.thaliaCaption2.weight(.semibold) }
}

// MARK: v13 type – display roles (docs/DESIGN-v13.md §2)

extension Font {
    /// v13: the title of a hero or a screen's first card ("KW49", "Woche 27 von 53", "Freitag") – rounded and bold, so
    /// heads read as Thalia's own without a custom font.
    static var displayTitle: Font { .system(.title2, design: .rounded, weight: .bold) }
    /// v13: a big number outside a ring (a tile's value on a hero, the focus total).
    static var metricDisplay: Font { .system(.title, design: .rounded, weight: .bold).monospacedDigit() }
    /// v13: the small caps-like label above a value ("FOKUS", "HEUTE") – a caption in semibold with a little tracking.
    static var eyebrow: Font { Font.thaliaCaption.weight(.semibold) }
}

// MARK: v13 motion – feedback, never decoration; everything still with "Bewegung reduzieren" (§2 "Bewegung")

enum Motion {
    /// A tap's answer: a mark, a chip, a step.
    static let tap: Animation = .snappy(duration: 0.28)
    /// Something that fills or arrives: rings, bars, a card that opens.
    static let reveal: Animation = .spring(response: 0.7, dampingFraction: 0.86)
    /// A page or a section that moves.
    static let page: Animation = .smooth(duration: 0.35)
    /// v16: a finger on a surface – quick in, a soft spring back out.
    static let press: Animation = .spring(response: 0.22, dampingFraction: 0.7)

    /// v18: the system's "Bewegung reduzieren" where no environment is at hand (button actions, closures). Views
    /// keep reading `@Environment(\.accessibilityReduceMotion)`.
    static var isReduced: Bool {
        #if os(iOS)
        return UIAccessibility.isReduceMotionEnabled
        #elseif os(macOS)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        return false
        #endif
    }

    /// v18: the animation, or nil (no animation) with "Bewegung reduzieren".
    static func allowed(_ animation: Animation?) -> Animation? {
        isReduced ? nil : animation
    }
}

/// v18: `withAnimation` that respects "Bewegung reduzieren" – with it on, the change happens at once.
/// Always name the animation: `withMotion(Motion.tap) { page = target }`, `withMotion(Motion.page) { expanded.toggle() }`.
/// Kv14: calls that left it to the default crashed the Release compiler (Swift 6.3, whole-module, SIL verifier).
@discardableResult
func withMotion<Result>(_ animation: Animation? = Motion.tap, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.allowed(animation), body)
}

/// v18: the three press scales – small targets give a little more, wide ones less.
enum PressScale {
    /// Small targets: week cells, round buttons, chips.
    static let small: CGFloat = 0.92
    /// The default: buttons, tiles, segments.
    static let regular: CGFloat = 0.96
    /// Wide surfaces: cards, banners, full-width rows.
    static let wide: CGFloat = 0.98
}

/// v16: the press of a tappable surface (chips, mark segments, the head's controls, the accessory). It gives a
/// little under the finger and springs back, so the tap is felt before the answer arrives. With "Bewegung
/// reduzieren" only the opacity answers. Same hit area and layout as `.plain`: the scale is a pure effect.
/// v18: on the Mac a faint fill (`corner`) behind the surface answers the pointer.
struct ThaliaPressStyle: ButtonStyle {
    var scale: CGFloat = PressScale.regular
    /// The corner radius of the Mac's hover fill – match the surface (`Radius.card` for cards).
    var corner: CGFloat = Radius.control

    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, scale: scale, corner: corner)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        let scale: CGFloat
        let corner: CGFloat

        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        /// The Mac's hover fill: 5 % under the pointer (not on a disabled button), else nothing.
        private var hoverOpacity: Double {
            hovering && isEnabled ? 0.05 : 0
        }

        var body: some View {
            hoverable(configuration.label)
                .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
                .opacity(configuration.isPressed ? 0.82 : 1)
                .animation(reduceMotion ? nil : Motion.press, value: configuration.isPressed)
        }

        /// The Mac only: the hover fill behind the label. iPhone and iPad: the label as it is.
        @ViewBuilder
        private func hoverable<Content: View>(_ content: Content) -> some View {
            #if os(macOS)
            content
                .background {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(Color.primary.opacity(hoverOpacity))
                        .accessibilityHidden(true)
                }
                .onHover { hovering = $0 }
            #else
            content
            #endif
        }
    }
}

/// v17: a row inside a card lights up under the finger, like a list row, instead of shrinking inside its card.
/// v18: on the Mac it lights up more faintly under the pointer; no animation with "Bewegung reduzieren".
struct ThaliaRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration

        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        /// Pressed 6 %, under the Mac's pointer 4 %, else nothing.
        private var fill: Double {
            if configuration.isPressed { return 0.06 }
            return hovering && isEnabled ? 0.04 : 0
        }

        var body: some View {
            hoverable(configuration.label.background(Color.primary.opacity(fill)))
                .animation(reduceMotion ? nil : Motion.press, value: configuration.isPressed)
        }

        /// The Mac only: track the pointer. iPhone and iPad: the row as it is.
        @ViewBuilder
        private func hoverable<Content: View>(_ content: Content) -> some View {
            #if os(macOS)
            content
                .onHover { hovering = $0 }
            #else
            content
            #endif
        }
    }
}

extension ButtonStyle where Self == ThaliaRowPressStyle {
    static var thaliaRowPress: ThaliaRowPressStyle { ThaliaRowPressStyle() }
}

extension ButtonStyle where Self == ThaliaPressStyle {
    /// A tappable surface that gives a little under the finger (`ThaliaPressStyle`).
    static var thaliaPress: ThaliaPressStyle { ThaliaPressStyle() }
    /// The same with a stronger or lighter give – small targets take a little more, wide ones less (`PressScale`).
    static func thaliaPress(scale: CGFloat) -> ThaliaPressStyle { ThaliaPressStyle(scale: scale) }
    /// v18: the same with the corner of the Mac's hover fill (`Radius.card` for cards).
    static func thaliaPress(scale: CGFloat, corner: CGFloat) -> ThaliaPressStyle {
        ThaliaPressStyle(scale: scale, corner: corner)
    }
}

// MARK: Surfaces – only here, so `Color.x` and `.background(.x, in:)` both work (§5.7)

extension ShapeStyle where Self == Color {
    /// Level 0: the screen (iOS systemGroupedBackground, Mac windowBackgroundColor).
    static var surfaceBackground: Color { Color.groupedBackground }

    /// Level 1: a card (iOS secondarySystemGroupedBackground, Mac controlBackgroundColor).
    static var surfaceCard: Color { Color.cardBackground }

    /// Level 2: a surface inside a card – unanswered mark buttons, chips, tiles, fields.
    static var surfaceInset: Color {
        #if os(iOS)
        Color(uiColor: .tertiarySystemFill)
        #elseif os(macOS)
        Color(nsColor: .quaternarySystemFill)
        #else
        Color.white.opacity(0.12)
        #endif
    }

    /// A hairline: the Mac's card edge, dividers.
    static var hairline: Color {
        #if os(iOS)
        Color(uiColor: .separator)
        #elseif os(macOS)
        Color(nsColor: .separatorColor)
        #else
        Color.white.opacity(0.2)
        #endif
    }

    /// v18: secondary text that stays secondary inside list heads and footers – the hierarchical `.secondary`
    /// compounds with the dimming the list already applies there (1.7:1). iOS secondaryLabel, Mac
    /// secondaryLabelColor; both darken further with "Kontrast erhöhen".
    static var textSecondary: Color {
        #if os(iOS)
        Color(uiColor: .secondaryLabel)
        #elseif os(macOS)
        Color(nsColor: .secondaryLabelColor)
        #else
        Color.secondary
        #endif
    }

    /// v18: the third text level (placeholders, a value not yet there) – iOS tertiaryLabel, Mac tertiaryLabelColor.
    static var textTertiary: Color {
        #if os(iOS)
        Color(uiColor: .tertiaryLabel)
        #elseif os(macOS)
        Color(nsColor: .tertiaryLabelColor)
        #else
        Color.secondary.opacity(0.7)
        #endif
    }

    /// v18: the warm "Papier" canvas behind lists (`thaliaCanvas()`). v19 (Unison Buddy): light #F8F7F4, the suite's
    /// warm background; dark stays #0E0D0C, under the system's dark cards. Cards stay `.surfaceCard`.
    static var paper: Color {
        Color.adaptive(light: Color(red: 0xF8 / 255, green: 0xF7 / 255, blue: 0xF4 / 255),
                       dark: Color(red: 0.055, green: 0.051, blue: 0.047))
    }

    /// v19 (Unison Buddy): Thalia's brand gold for graphics – rings, bars, the progress arc – never for text (light
    /// #B28216 is 3.4:1 on white, enough for a graphic; dark #F1CD79). Text and controls take the accent (#8A5A00 light,
    /// 5.9:1 on white; #F1CD79 dark).
    static var brandGold: Color {
        Color.adaptive(light: Color(red: 0xB2 / 255, green: 0x82 / 255, blue: 0x16 / 255),
                       dark: Color(red: 0xF1 / 255, green: 0xCD / 255, blue: 0x79 / 255))
    }

    /// v19 (Unison Buddy): the information status („im Plan“, „auf Kurs“, „im Rahmen“) – blue, so it can't be mixed up
    /// with the gold accent or the amber "behind". Light #2459AE (6.7:1 on white), dark #A8C8FF (10:1 on the dark card).
    static var statusInfo: Color {
        Color.adaptive(light: Color(red: 0x24 / 255, green: 0x59 / 255, blue: 0xAE / 255),
                       dark: Color(red: 0xA8 / 255, green: 0xC8 / 255, blue: 0xFF / 255))
    }

    /// Text and symbols on a status fill (a chosen mark): white in light mode, black in dark mode.
    static var onStatusFill: Color { Color.adaptive(light: .white, dark: .black) }

    /// Audit v12: status words and symbols in the marks' readable colours (R44, assets "Mark…Text") – the system
    /// green and orange reach only 2.2–2.4:1 on white. Fills and bars keep their own colours.
    static var statusGreen: Color { Color("MarkDoneText") }
    static var statusOrange: Color { Color("MarkPartialText") }
    static var statusRed: Color { Color("MarkMissedText") }

    /// Audit v12: the fill of a chosen "Entfällt" – opaque, so `.onStatusFill` reads on it in both modes.
    static var notApplicableFill: Color {
        Color.adaptive(light: Color(red: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255),
                       dark: Color(red: 0xAE / 255, green: 0xAE / 255, blue: 0xB2 / 255))
    }
}

// MARK: Building blocks

/// The one card: `Space.l` inside, `Radius.card`, `.surfaceCard`; on the Mac a 0.5-pt hairline edge; no shadow.
/// `accent`: a 3-pt stripe inside on the leading edge.
struct ThaliaCard: ViewModifier {
    var padding: CGFloat = Space.l
    var accent: Color?

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(.surfaceCard, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                // Kv12: the stripe is clipped by the card's own shape, so it follows the rounded leading corners
                // (a 3-pt-wide rounded shape capped its radius at 1.5 pt and stuck out past the curve).
                if let accent {
                    Rectangle()
                        .fill(accent)
                        .frame(width: 3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay { edge }
    }

    /// The Mac's hairline edge (cards on the window background need one there).
    @ViewBuilder
    private var edge: some View {
        #if os(macOS)
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(.hairline, lineWidth: 0.5)
            .accessibilityHidden(true)
        #else
        EmptyView()
        #endif
    }
}

extension View {
    /// The one card of the app (replaces the kit's `.card()` and the old `SurfaceCard`).
    func thaliaCard(padding: CGFloat = Space.l, accent: Color? = nil) -> some View {
        modifier(ThaliaCard(padding: padding, accent: accent))
    }

    /// The primary action in content – at most one per screen: a filled capsule, large, in `accentFill` (its white
    /// text stays readable in dark mode, R44). No glass in content (kit rule: glass only for floating controls).
    /// `size: .small` for the confirming button inside a row or a banner.
    func thaliaPrimaryAction(size: ControlSize = .large) -> some View {
        self.buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(size)
            .tint(Color.accentFill)
    }

    /// A secondary action: an outlined capsule in the accent.
    func thaliaSecondaryAction() -> some View {
        self.buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Brand.accent)
    }

    /// A number that changes: tabular digits and a numeric transition.
    func thaliaNumber() -> some View {
        self.monospacedDigit()
            .contentTransition(.numericText())
    }

    /// Date and time pickers in German (16.11.26, 23:00) like every other date in the app, also
    /// on a device set to another language.
    func thaliaDateLocale() -> some View {
        environment(\.locale, Locale(identifier: "de_AT"))
    }
}

// MARK: v18 – line limits and the paper canvas

/// v18: a title's line limit that lifts at the accessibility text sizes (AX1 and up), so a long title wraps instead
/// of being cut off. Numbers and keys keep `.lineLimit(1)`.
struct AdaptiveLineLimit: ViewModifier {
    let limit: Int
    @Environment(\.dynamicTypeSize) var size

    func body(content: Content) -> some View {
        content.lineLimit(size.isAccessibilitySize ? nil : limit)
    }
}

/// v18 "Papier & Tinte": the warm paper canvas (`Color.paper`) behind a list, a form or a scroll view – only when
/// it is turned on (`appearance.paper`, on by default since v19). Off, nothing changes: the list keeps its own background
/// (`.automatic` is the default) and the canvas behind it is empty. Both modifiers stay in place either way, so
/// turning it on or off doesn't rebuild the screen (scroll position and open sections stay). A list's own
/// `.scrollContentBackground(…)` goes before (inside) `.thaliaCanvas()`, so the list's own setting still wins.
struct ThaliaCanvas: ViewModifier {
    @AppStorage("appearance.paper") private var paper = true

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(paper ? Visibility.hidden : Visibility.automatic)
            .background { canvas }
    }

    @ViewBuilder
    private var canvas: some View {
        if paper {
            Color.paper.ignoresSafeArea()
        }
    }
}

extension View {
    /// v18: `lineLimit(n)` that lifts at the accessibility text sizes (`AdaptiveLineLimit`) – for titles.
    func thaliaLineLimit(_ n: Int) -> some View {
        modifier(AdaptiveLineLimit(limit: n))
    }

    /// v18: the paper canvas behind a screen's list or scroll view, when turned on (`ThaliaCanvas`).
    func thaliaCanvas() -> some View {
        modifier(ThaliaCanvas())
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// v17: a time of day the German way ("07:00") – on a device set to English the entries said "7:00 AM". Format it
    /// to a string first (`date.formatted(.thaliaTime)`): `Text(date, format:)` would put the device's language back.
    static var thaliaTime: Date.FormatStyle {
        .dateTime.hour().minute().locale(Locale(identifier: "de_AT"))
    }
}

/// The one section head (§2 "Abschnittsköpfe"): sentence case, no symbol, on the right optionally a value or a text
/// action ("Alle", "Leseliste"). In lists: `Section { … } header: { SectionHeader("Ergebnisse") }`.
struct SectionHeader: View {
    let title: String
    var trailing: String?
    var action: (title: String, run: @MainActor () -> Void)?

    init(_ title: String, trailing: String? = nil, action: (title: String, run: @MainActor () -> Void)? = nil) {
        self.title = title
        self.trailing = trailing
        self.action = action
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(title)
                .font(.sectionTitle)
                .foregroundStyle(Color.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s)
            if let trailing {
                Text(trailing)
                    .font(.metricInline)
                    .foregroundStyle(Color.textSecondary)
            }
            if let action {
                Button(action.title, action: action.run)
                    .font(.rowDetail)
                    .buttonStyle(.borderless)
                    .tint(Brand.accent)
            }
        }
        .textCase(nil)
    }
}

/// A status word in a capsule ("im Rückstand", "✓ ab 8", "läuft"): the status colour on its soft surface.
struct StatusPill: View {
    let text: String
    let tint: StatusTint

    init(_ text: String, tint: StatusTint) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text)
            .font(.badgeLabel)
            .lineLimit(1)
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xxs)
            .foregroundStyle(tint.color)
            .background(tint.color.soft(), in: .capsule)
    }
}

// MARK: v13 signature – the ring (docs/DESIGN-v13.md §2 "Ring")

/// The one ring of the app – heroes, score rings, the day's fill, the category chips. A soft track in the tint, the
/// arc as a gradient from a lighter tint to the full tint with round caps; it fills from zero when it appears and
/// moves with a spring when the value changes (still with "Bewegung reduzieren"). Content in the middle is the
/// caller's (`ProgressRing(progress:) { Text("8,4") }`).
struct ProgressRing<Center: View>: View {
    /// 0…1; clamped.
    let progress: Double
    var tint: Color = Color.brandGold
    var lineWidth: CGFloat = 8
    /// The track; nil = the tint at 16 %.
    var track: Color?
    /// Fill from zero on appear (off for PDFs and images rendered off screen).
    var animatesIn = true
    private let center: Center

    @State private var appeared = false

    init(progress: Double, tint: Color = Color.brandGold, lineWidth: CGFloat = 8, track: Color? = nil, animatesIn: Bool = true,
         @ViewBuilder center: () -> Center) {
        self.progress = progress
        self.tint = tint
        self.lineWidth = lineWidth
        self.track = track
        self.animatesIn = animatesIn
        self.center = center()
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clamped: Double { min(1, max(0, progress.isFinite ? progress : 0)) }
    private var shown: Double { (appeared || !animatesIn || reduceMotion) ? clamped : 0 }

    /// Lighter at the start, full at the end of the arc – the gradient spans only the filled part.
    private var arcStyle: AngularGradient {
        let start: Color = tint.mix(with: .white, by: 0.28)
        return AngularGradient(colors: [start, tint], center: .center,
                               startAngle: .degrees(0), endAngle: .degrees(max(1, 360 * clamped)))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(track ?? tint.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(shown))
                .stroke(arcStyle, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center
        }
        .animation(reduceMotion ? nil : Motion.reveal, value: shown)
        .onAppear { appeared = true }
        .accessibilityHidden(true)
    }
}

extension ProgressRing where Center == EmptyView {
    init(progress: Double, tint: Color = Color.brandGold, lineWidth: CGFloat = 8, track: Color? = nil, animatesIn: Bool = true) {
        self.init(progress: progress, tint: tint, lineWidth: lineWidth, track: track, animatesIn: animatesIn) { EmptyView() }
    }
}

// MARK: v13 – explanations fold (D15/A11)

/// A long explanation as one calm line: the summary in `.hint`, "Mehr" opens the rest in place. Replaces footers and
/// intro paragraphs of more than two lines – nothing is lost, it only waits until asked.
struct InfoNote: View {
    let summary: String
    var detail: String?
    var symbol = "info.circle"

    @State private var expanded = false

    init(_ summary: String, detail: String? = nil, symbol: String = "info.circle") {
        self.summary = summary
        self.detail = detail
        self.symbol = symbol
    }

    private var hasMore: Bool { !(detail ?? "").isEmpty }

    /// Closed: the summary. Open: the whole text – the detail alone where it starts with the summary (the original
    /// text kept whole), else summary and detail as two paragraphs.
    private var shownText: String {
        guard expanded, let detail, !detail.isEmpty else { return summary }
        return detail.hasPrefix(summary) ? detail : summary + "\n" + detail
    }

    /// CI run 60: "Mehr" / "Weniger" ends the text in the accent (as in the App Store) instead of standing alone on
    /// a line of its own; the whole note is the button.
    private var note: Text {
        let main: Text = Text(shownText).foregroundStyle(Color.textSecondary)
        guard hasMore else { return main }
        let toggle: Text = Text(expanded ? "Weniger" : "Mehr").fontWeight(.semibold).foregroundStyle(Brand.accent)
        return Text("\(main) \(toggle)")
    }

    private var content: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: symbol)
                .foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            note
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.hint)
        .textCase(nil)
    }

    var body: some View {
        if hasMore {
            Button {
                withMotion(Motion.page) { expanded.toggle() }
            } label: {
                content.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Erklärung zuklappen" : "Ganze Erklärung zeigen")
        } else {
            content
        }
    }
}

// MARK: Contrast (R44)
// WCAG contrast ratios, computed from sRGB relative luminance. `Brand.accent` and the goal colours
// (`GoalPalette.colors`) stay as they are.

extension Color {
    /// The action fill behind white text and symbols (asset "ThaliaAccentFill").
    /// v19 (Unison Buddy, Thalia tokens): ocher #8A5A00 in both modes – white on it 5.93:1 (white on the dark accent
    /// #F1CD79 would be 1.6:1, so that one stays for tints, outlines and text). "Kontrast erhöhen": #6B4500 – white on
    /// it 8.5:1. The accent itself ("AccentColor") is #8A5A00 light (5.9:1 on white) and #F1CD79 dark (11:1 on the
    /// dark card); with "Kontrast erhöhen" #6B4500 and #FFE0A0. Until 1.17 both were teal (#13707F).
    static var accentFill: Color { Color("ThaliaAccentFill") }
}

extension Optional where Wrapped == Mark {
    /// Text and symbols in a mark's colour – buttons, week cells, short symbols (assets "Mark…Text").
    /// Light mode, darker than the system colours (those reach only 2.2–3.6:1 on white):
    ///   Erledigt #1E7D3A – 5.19:1 on white, 4.78:1 on its light tint (opacity 0.1);
    ///   Teilweise #A85700 – 5.21:1 on white, 4.81:1 on its light tint (opacity 0.1);
    ///   Nicht erledigt #C62828 – 5.62:1 on white, 4.92:1 on its light tint (opacity 0.1).
    /// Dark mode: the system colours #30D158, #FF9F0A, #FF453A – 8.4, 8.3 and 5.0:1 on the dark card.
    /// v12: also the fill of a chosen mark button, with `.onStatusFill` on it (light 5.2–5.6:1, dark 6.2–10.4:1).
    /// v18 "Kontrast erhöhen" (asset entries "contrast: high"), ≥ 7:1 on white and on the dark card:
    ///   light #145C2A, #8A4500, #A01818 (8.1, 7.2, 8.0:1); dark #5BE07F, #FFB340, #FF8A80 (10.1, 9.5, 7.5:1).
    var textColor: Color {
        switch self {
        case .done?: Color("MarkDoneText")
        case .partial?: Color("MarkPartialText")
        case .missed?: Color("MarkMissedText")
        case .notApplicable?: Color.secondary
        case nil: Color.secondary.opacity(0.6)
        }
    }
}

// MARK: Status colours (v11 §1.2.4, P1.16, P7.2)

/// The one colour mapping for weekly targets and annual-goal results – by status only, never by how close a
/// value is (KR2-5): green reached / kept ("erreicht", "eingehalten"), blue on plan / on track / within
/// the limit ("im Plan", "auf Kurs", "im Rahmen"; v19 `statusInfo`, the accent until 1.17), orange behind / too fast / still open ("hinter dem Plan",
/// "im Rückstand", "zu schnell", "noch offen"), red missed / exceeded ("nicht erreicht", "überschritten"), grey
/// without a value. `StatusTint(target.pace.status).color`, `StatusTint(line.statusKind).color` – pass a typed status
/// (`StatusTint(.behind)` alone is ambiguous: both status types have `.behind`).
struct StatusTint: Equatable {
    enum Kind: Equatable, Sendable {
        case reached, onPlan, behind, missed, noValue
    }

    let kind: Kind

    init(kind: Kind) {
        self.kind = kind
    }

    /// A weekly target's pace (`Pace.status`), limits included ("im Rahmen" / "überschritten").
    init(_ status: PaceStatus) {
        switch status {
        case .reached: kind = .reached
        case .onPlan, .withinLimit: kind = .onPlan
        case .behind, .open: kind = .behind
        case .missed, .overLimit: kind = .missed
        }
    }

    /// A result (`ResultProgress.status`, `GoalResultLine.statusKind`) – with a limit `.behind` reads "zu schnell",
    /// `.reached` "eingehalten" and `.missed` "überschritten", in the same colours. Nothing recorded yet and no
    /// target: grey.
    init(_ status: ResultProgress.Status) {
        switch status {
        case .reached: kind = .reached
        case .onTrack: kind = .onPlan
        case .behind: kind = .behind
        case .missed: kind = .missed
        case .open, .untargeted: kind = .noValue
        }
    }

    /// Words, symbols and bars in the status colour. Green, orange and red are the marks' readable text colours
    /// (assets "Mark…Text", R44), the accent is the app's.
    var color: Color {
        switch kind {
        case .reached: Color("MarkDoneText")
        case .onPlan: Color.statusInfo
        case .behind: Color("MarkPartialText")
        case .missed: Color("MarkMissedText")
        case .noValue: Color.secondary
        }
    }
}

extension TrackCategory {
    var color: Color { GoalPalette.color(category: key) }

    /// v18: text and symbols in the category's (its goal's) colour – stronger with "Kontrast erhöhen". Read the
    /// contrast at the call site: `@Environment(\.colorSchemeContrast) private var contrast`, then
    /// `.foregroundStyle(category.goalInk(contrast: contrast))`. Bars, rings and dots keep `color`.
    func goalInk(contrast: ColorSchemeContrast) -> Color {
        GoalPalette.ink(goal: key, highContrast: contrast == .increased)
    }

    /// "Ernährung und Gewicht" → "Ernährung", "Morgenroutine und Fokus" → "Morgenroutine".
    var shortTitle: String {
        let first = title.split(whereSeparator: { $0 == " " || $0 == "&" || $0 == "/" }).first.map(String.init) ?? title
        return first.count > 13 ? String(first.prefix(12)) + "." : first
    }
}

extension AnnualGoal {
    var color: Color { GoalPalette.color(goal: key) }

    /// v18: text and symbols in the goal's colour – stronger with "Kontrast erhöhen" (see `TrackCategory.goalInk`).
    func goalInk(contrast: ColorSchemeContrast) -> Color {
        GoalPalette.ink(goal: key, highContrast: contrast == .increased)
    }
}

// MARK: Screen titles (K1)

extension View {
    /// v12 (K1): the second title line of a main screen – under the window title on the Mac, under the inline title
    /// on iPhone and iPad (Ziele and Rückblick, like the title menus of Heute and Woche).
    @ViewBuilder
    func screenSubtitle(_ text: String) -> some View {
        #if os(macOS)
        navigationSubtitle(text)
        #elseif os(iOS)
        navigationSubtitle(text)
            .toolbarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
