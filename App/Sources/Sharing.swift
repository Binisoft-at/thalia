import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import ThaliaCore
#if os(macOS)
import AppKit
#endif

// V12: livelier overviews (animated gradient heads, a small celebration), V13: share a day or a
// week as an image in a few designed templates, V1: the week as a PDF with every category.

// MARK: Animated gradient

/// A slowly moving mesh gradient in Thalia's colours. Still when "Bewegung reduzieren" is on. v11 P6.11: it pauses
/// while the scene isn't active (iOS: in the background; Mac: also while the window isn't key or the app isn't in
/// front) – no 20 frames a second for nobody. v12 (F13): it comes to rest after 10 s. In the app it only carries a
/// celebration (2.3 s); the PDF and share images draw it still.
struct AuroraBackground: View {
    var palette: [Color] = AuroraBackground.thalia
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @Environment(\.controlActiveState) private var controlActiveState
    #endif
    /// F13: true once the gradient has moved for 10 s.
    @State private var resting = false

    /// The gradient moves only while someone can see it, and only for its first 10 s.
    private var isLive: Bool {
        #if os(macOS)
        return !resting && scenePhase == .active && (controlActiveState == .key || controlActiveState == .active)
        #else
        return !resting && scenePhase == .active
        #endif
    }

    /// v19 (Unison Buddy): Thalia's warm ochers with a touch of her coral flag – deep enough for white text (the middle
    /// #9A6508 is 4.9:1); teal, blue and violet until 1.17.
    static let thalia: [Color] = [
        rgb(0x7A4B00), rgb(0xB07A12), rgb(0xA34A33),
        rgb(0x8A5A00), rgb(0x9A6508), rgb(0xB5573D),
        rgb(0x523200), rgb(0x7A4B00), rgb(0x8F5F0A),
    ]

    private static func rgb(_ hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    var body: some View {
        if animated && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 20, paused: !isLive)) { timeline in
                mesh(time: timeline.date.timeIntervalSinceReferenceDate)
            }
            .task {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                resting = true
            }
        } else {
            mesh(time: 0)
        }
    }

    private func mesh(time: Double) -> some View {
        let wobble: Float = Float(sin(time * 0.35)) * 0.12
        let drift: Float = Float(cos(time * 0.27)) * 0.10
        let points: [SIMD2<Float>] = [
            [0, 0], [0.5 + drift, 0], [1, 0],
            [0, 0.5 - wobble], [0.5 + wobble, 0.5 + drift], [1, 0.5 + wobble],
            [0, 1], [0.5 - drift, 1], [1, 1],
        ]
        return MeshGradient(width: 3, height: 3, points: points, colors: palette)
    }
}

/// v12 (A2): how a hero looks – `.calm` in the app (the card with a breath of the accent), `.aurora` on the gradient
/// with white text (PDF, share images, and for 2.3 s when a closing celebrates).
enum HeroStyle {
    case calm, aurora
}

/// The head of an overview: big number, a ring, a title and up to three facts. v12 (A2): calm by default – the
/// same card as everywhere, the ring in the accent, no white on a gradient; a celebration lays the gradient over it
/// for 2.3 s.
struct HeroCard: View {
    let title: String
    let subtitle: String
    /// The big number ("8,25" or "62 %").
    let value: String
    let caption: String
    /// 0…1 for the ring.
    let progress: Double
    var facts: [(String, String)] = []
    var celebrate = false
    /// Still gradient (PDF and images).
    var animated = true
    /// R55: smaller ring and padding, at most two facts (iPhone week).
    var compact = false
    var style: HeroStyle = .calm

    /// v12: the gradient of a celebration, for 2.3 s.
    @State private var glowing = false

    private var ringSize: CGFloat { compact ? 68 : 96 }
    private var ringWidth: CGFloat { compact ? 7 : 9 }
    private var valueSize: CGFloat { compact ? 22 : 30 }
    private var cardPadding: CGFloat { compact ? Space.m : Space.l }
    private var maxFacts: Int { compact ? 2 : 3 }

    private var shownStyle: HeroStyle { glowing ? .aurora : style }
    private var onGradient: Bool { shownStyle == .aurora }

    private var primaryText: Color { onGradient ? Color.white : Color.primary }
    private var secondaryText: Color { onGradient ? Color.white.opacity(0.85) : Color.secondary }
    private var ringTrack: Color { onGradient ? Color.white.opacity(0.22) : Color.surfaceInset }
    private var ringTint: Color { onGradient ? Color.white : Color.brandGold }

    var body: some View {
        HStack(alignment: .center, spacing: compact ? Space.m : Space.l) {
            ring
            VStack(alignment: .leading, spacing: compact ? Space.xxs : Space.xs) {
                // v13: the hero's title in the display role – rounded and bold, a size smaller when compact.
                Text(title)
                    .font(compact ? .system(.headline, design: .rounded, weight: .bold) : .displayTitle)
                    .foregroundStyle(primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.rowDetail)
                    .foregroundStyle(secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                factsGrid
                    .padding(.top, Space.xxs)
            }
            Spacer(minLength: 0)
        }
        .padding(cardPadding)
        .background { background }
        .overlay {
            if celebrate { CelebrationView() }
        }
        .onChange(of: celebrate) { _, isOn in
            if isOn { glow() }
        }
        // Only when a closing turns the celebration on – never just for looking at it again (R72).
        .sensoryFeedback(.success, trigger: celebrate) { _, isOn in isOn }
        .accessibilityElement(children: .combine)
    }

    private var ring: some View {
        ZStack {
            // v13: the signature ring; off screen (PDF, images) it is drawn full at once.
            ProgressRing(progress: progress, tint: ringTint, lineWidth: ringWidth, track: ringTrack, animatesIn: animated)
            VStack(spacing: 0) {
                // Inside the ring the number keeps a size of its own (A8), shrinking rather than overflowing.
                Text(value)
                    .font(.system(size: valueSize, weight: .bold, design: .rounded))
                    .foregroundStyle(primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .thaliaNumber()
                Text(caption)
                    .font(.badgeLabel)
                    .foregroundStyle(secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(compact ? 7 : 10)
        }
        .frame(width: ringSize, height: ringSize)
        .overlay(alignment: .topTrailing) {
            // Always there (hidden), so the bounce sees `celebrate` change (R39).
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(onGradient ? Color.white : Brand.accent)
                .opacity(celebrate ? 1 : 0)
                .symbolEffect(.bounce, value: celebrate)
                .offset(x: 8, y: -6)
                .accessibilityHidden(true)
        }
    }

    private var shownFacts: [(String, String)] { Array(facts.prefix(maxFacts)) }

    /// v13: a value never breaks inside ("3/6 ·⏎1 krank", CI run 60). Label and value in two aligned columns where
    /// every line fits; else each fact as a small label over its value, side by side; else one under the other.
    private var factsGrid: some View {
        ViewThatFits(in: .horizontal) {
            Grid(alignment: .leading, horizontalSpacing: Space.s, verticalSpacing: Space.xxs) {
                ForEach(Array(shownFacts.enumerated()), id: \.offset) { _, fact in
                    GridRow(alignment: .firstTextBaseline) {
                        factLabel(fact.0)
                        factValue(fact.1)
                    }
                }
            }
            HStack(alignment: .top, spacing: Space.l) {
                ForEach(Array(shownFacts.enumerated()), id: \.offset) { _, fact in
                    factStack(fact)
                }
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Array(shownFacts.enumerated()), id: \.offset) { _, fact in
                    factStack(fact)
                }
            }
        }
    }

    private func factStack(_ fact: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            factLabel(fact.0)
            factValue(fact.1)
        }
    }

    private func factLabel(_ text: String) -> some View {
        Text(text)
            .font(.rowMeta)
            .foregroundStyle(secondaryText)
    }

    private func factValue(_ text: String) -> some View {
        Text(text)
            .font(.metricInline)
            .foregroundStyle(primaryText)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    }

    /// The calm card's breath of the accent, from the top leading corner.
    private var accentBreath: LinearGradient {
        LinearGradient(colors: [Brand.accent.soft(), Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    @ViewBuilder
    private var background: some View {
        if onGradient {
            AuroraBackground(animated: animated && style == .calm)
                .clipShape(shape)
                .transition(.opacity)
        } else {
            shape
                .fill(.surfaceCard)
                .overlay { shape.fill(accentBreath) }
                .overlay { HeroEdge(shape: shape) }
        }
    }

    /// v12: a closing that celebrates shows the gradient for 2.3 s, then the calm card again.
    private func glow() {
        guard style == .calm else { return }
        withMotion(Animation.easeIn(duration: 0.3)) { glowing = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            withMotion(Animation.easeOut(duration: 0.8)) { glowing = false }
        }
    }
}

/// The Mac's hairline around the calm hero (like `thaliaCard()`); nothing on iPhone and iPad.
private struct HeroEdge: View {
    let shape: RoundedRectangle

    var body: some View {
        #if os(macOS)
        shape.strokeBorder(.hairline, lineWidth: 0.5)
        #else
        EmptyView()
        #endif
    }
}

/// A short burst of dots for a good day or week. Nothing moves with "Bewegung reduzieren". v11 P6.11: the timeline
/// stops once the burst is over (2,3 s) – it looks the same, without drawing on forever.
struct CelebrationView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var finished = false

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: nil, paused: finished)) { timeline in
                Canvas { context, size in
                    CelebrationView.draw(&context, size: size, elapsed: timeline.date.timeIntervalSince(start))
                }
            }
            .allowsHitTesting(false)
            .onAppear { start = Date() }
            .task {
                try? await Task.sleep(nanoseconds: 2_300_000_000)
                finished = true
            }
        }
    }

    private static func draw(_ context: inout GraphicsContext, size: CGSize, elapsed: Double) {
        guard elapsed < 2.2 else { return }
        let centerX: Double = Double(size.width) / 2
        let centerY: Double = Double(size.height) / 2
        let alpha: Double = max(0, 1 - elapsed / 2.2)
        let fall: Double = 40 * elapsed * elapsed
        let colors: [Color] = [.white, .yellow, .mint, .pink]
        for index in 0..<28 {
            let seed: Double = Double(index) * 12.9898
            let angle: Double = seed.truncatingRemainder(dividingBy: 6.283)
            let speed: Double = 60 + (seed * 7).truncatingRemainder(dividingBy: 90)
            let distance: Double = speed * elapsed
            let x: Double = centerX + cos(angle) * distance
            let y: Double = centerY + sin(angle) * distance + fall
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 5, height: 5)),
                         with: .color(colors[index % colors.count].opacity(alpha)))
        }
    }
}

// MARK: Share images (V13)

/// A share sheet to open (Identifiable for `.sheet(item:)`).
struct ShareRequest: Identifiable {
    let id = UUID()
    let content: ShareContent
}

/// What a share card shows – a day or a week.
struct ShareContent {
    var title: String
    var subtitle: String
    var score: Double?
    var fill: Double
    var goalScores: [Double?]
    var goalTitles: [String]
    var facts: [(String, String)]
    var motto: String
    /// v11 P6.5: the text in the ring instead of the score or the share ("–" on a sick or holiday day); nil: as before.
    var ringText: String? = nil
    /// v11 P6.5, P6.9: the line under it instead of "von 10" / "erfasst" ("Krank", "bisher"); nil: as before.
    var ringCaption: String? = nil

    @MainActor
    static func day(_ day: DayKey, context: WeekContext) -> ShareContent {
        let overall: DayOverall? = context.score.days[day]
        var goalScores: [Double?] = []
        for goal in context.goals {
            let scores: [Double] = context.categories(of: goal).compactMap { context.score.category($0.key, on: day).score }
            goalScores.append(scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count))
        }
        let complete: Int = context.categories.filter { context.score.category($0.key, on: day).isComplete && context.score.category($0.key, on: day).due > 0 }.count
        let totals = context.workTotals(on: day)
        var facts: [(String, String)] = [("Erfasst", "\(percent(overall?.coverage ?? 0)) %"), ("Kategorien komplett", "\(complete)")]
        let excused: Bool = context.isExcused(day)
        // v8: a sick or holiday day doesn't count.
        if excused { facts = [(context.excusedName(day), "zählt nicht")] }
        if !totals.isEmpty { facts.append(("Fokus", totals.shortText)) }
        var content = ShareContent(title: day.longLabel, subtitle: context.week.label, score: context.isClosed(day) ? overall?.score : nil,
                                   fill: overall?.coverage ?? 0, goalScores: goalScores, goalTitles: context.goals.map(\.title),
                                   facts: facts, motto: context.plan?.title ?? "")
        if excused {
            // v11 P6.5: an empty ring with "–" and "Krank" – not a full one.
            content.score = nil
            content.fill = 0
            content.ringText = "–"
            content.ringCaption = context.excusedName(day)
        }
        return content
    }

    /// v11 P6.1: a frozen closed week shows the score and goal scores it stored; P6.9: a week that isn't closed is a
    /// "Zwischenstand" – its ring says "bisher".
    @MainActor
    static func week(_ context: WeekContext) -> ShareContent {
        let totals = context.workTotals()
        let scored: Int = context.shownGoalsScored
        let total: Int = context.score.goalsTotal
        // v8: "3/5 · 2 krank" – sick and holiday days don't count.
        var facts: [(String, String)] = [("Ziele bewertet", "\(scored)/\(total)"),
                                         ("Tage abgeschlossen", context.closedDaysText)]
        if context.score.isExcused { facts[0] = ("Woche", "zählt nicht") }
        if !totals.isEmpty { facts.append(("Fokus", totals.shortText)) }
        let subtitle: String = context.isClosed ? "Meine Woche" : "Zwischenstand"
        var content = ShareContent(title: "\(context.week.label) · \(context.week.rangeLabel)", subtitle: subtitle,
                                   score: context.shownScore, fill: Double(scored) / Double(max(1, total)),
                                   goalScores: context.goals.map { context.scoredGoalScore($0.key) },
                                   goalTitles: context.goals.map(\.title), facts: facts, motto: context.plan?.title ?? "")
        if context.score.isExcused && content.score == nil {
            // A week of only sick or holiday days has no score – an empty ring, not a share of goals.
            content.fill = 0
            content.ringText = "–"
            content.ringCaption = "zählt nicht"
        } else if !context.isClosed && content.score != nil {
            content.ringCaption = "bisher"
        }
        return content
    }

    /// The number in the ring: the score, else the share recorded ("62 %"), unless `ringText` says otherwise.
    var shownRingText: String {
        if let ringText { return ringText }
        return score.map { Format.score($0) } ?? "\(percent(fill)) %"
    }

    /// The line under the number: "von 10" with a score, "erfasst" without, unless `ringCaption` says otherwise.
    var shownRingCaption: String {
        if let ringCaption { return ringCaption }
        return score == nil ? "erfasst" : "von 10"
    }
}

enum ShareTemplate: String, CaseIterable, Identifiable {
    case aurora, clear, night
    var id: String { rawValue }
    var title: String {
        switch self {
        case .aurora: "Aurora"
        case .clear: "Klar"
        case .night: "Nacht"
        }
    }
}

/// A 4:5 card (rendered at 1080 × 1350).
struct ShareCard: View {
    let content: ShareContent
    let template: ShareTemplate
    var showsGoalNames = false

    private var foreground: Color { template == .clear ? Color(red: 0.08, green: 0.16, blue: 0.20) : .white }
    private var accent: Color { template == .clear ? Brand.accent : .white }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Thalia", systemImage: "leaf.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                Text(content.subtitle)
                    .font(.system(size: 14, weight: .semibold))
                    .opacity(0.8)
            }
            Text(content.title)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            HStack(alignment: .center, spacing: 20) {
                ZStack {
                    Circle().stroke(accent.opacity(0.2), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: CGFloat(content.score.map { $0 / 10 } ?? content.fill))
                        .stroke(accent, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(content.shownRingText)
                            .font(.system(size: 38, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(content.shownRingCaption)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .opacity(0.75)
                    }
                    .padding(16)
                }
                .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(content.facts.prefix(3).enumerated()), id: \.offset) { _, fact in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(fact.1)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text(fact.0)
                                .font(.system(size: 12, weight: .medium))
                                .opacity(0.75)
                        }
                    }
                }
            }
            goals
            Spacer(minLength: 0)
            if !content.motto.isEmpty {
                Text("„\(content.motto)“")
                    .font(.system(size: 15, weight: .medium, design: .serif))
                    .italic()
                    .opacity(0.85)
                    .lineLimit(2)
            }
        }
        .foregroundStyle(foreground)
        .padding(28)
        .frame(width: 360, height: 450)
        .background { background }
        .environment(\.colorScheme, template == .clear ? .light : .dark)
    }

    @ViewBuilder
    private var background: some View {
        switch template {
        case .aurora:
            AuroraBackground(animated: false)
        case .clear:
            // v19: the warm paper into a soft gold (teal-white until 1.17).
            LinearGradient(colors: [Color(red: 0xF8 / 255, green: 0xF7 / 255, blue: 0xF4 / 255),
                                    Color(red: 0xF3 / 255, green: 0xE6 / 255, blue: 0xC8 / 255)],
                           startPoint: .top, endPoint: .bottom)
        case .night:
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.11)
                RadialGradient(colors: [Brand.accent.opacity(0.55), .clear], center: .topTrailing, startRadius: 10, endRadius: 320)
                RadialGradient(colors: [Color.purple.opacity(0.35), .clear], center: .bottomLeading, startRadius: 10, endRadius: 280)
            }
        }
    }

    private var goals: some View {
        VStack(alignment: .leading, spacing: 6) {
            // v11 P6.3: as many as there are.
            Text(Format.count(content.goalScores.count, "Jahresziel", "Jahresziele"))
                .font(.system(size: 12, weight: .semibold))
                .opacity(0.75)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(content.goalScores.enumerated()), id: \.offset) { index, score in
                    VStack(spacing: 3) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(accent.opacity(0.15))
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(accent.opacity(score == nil ? 0 : 0.95))
                                .frame(height: 70 * CGFloat((score ?? 0) / 10))
                        }
                        .frame(height: 70)
                        Text(showsGoalNames ? String(content.goalTitles[safe: index]?.prefix(3) ?? "") : "\(index + 1)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .opacity(0.8)
                    }
                }
            }
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Pick a template, preview, share as an image.
struct ShareSheet: View {
    let content: ShareContent
    @Environment(\.dismiss) private var dismiss
    @State private var template: ShareTemplate = .aurora
    @State private var showsGoalNames = false
    /// Mac: the picture as PNG for the save panel (R71).
    @State private var exportFile: ExportFile?
    @State private var exporting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Picker("Vorlage", selection: $template) {
                        ForEach(ShareTemplate.allCases) { template in
                            Text(template.title).tag(template)
                        }
                    }
                    .pickerStyle(.segmented)
                    ShareCard(content: content, template: template, showsGoalNames: showsGoalNames)
                        .clipShape(.rect(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    Toggle("Zielnamen statt Nummern", isOn: $showsGoalNames)
                    if let image = rendered {
                        ShareLink(item: image, preview: SharePreview(content.title, image: image)) {
                            Label("Bild teilen", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .thaliaPrimaryAction()
                    }
                    #if os(macOS)
                    Button(action: saveImage) {
                        Label("Bild sichern…", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    #endif
                    Text("Das Bild zeigt nur Zahlen und – wenn du willst – die Namen deiner Ziele, keine Einträge oder Notizen.")
                        .font(.rowMeta)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Teilen")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
            }
            .fileExporter(isPresented: $exporting, document: exportFile, contentType: .png,
                          defaultFilename: "Thalia-\(template.title)") { _ in
                exportFile = nil
            }
        }
        .thaliaSheetFrame(width: 480, height: 720)
    }

    #if os(macOS)
    /// R71: the card as a PNG into the save panel.
    @MainActor
    private func saveImage() {
        let renderer = ImageRenderer(content: ShareCard(content: content, template: template, showsGoalNames: showsGoalNames))
        renderer.scale = 3
        guard let cgImage = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else { return }
        exportFile = ExportFile(data: data)
        exporting = true
    }
    #endif

    @MainActor
    private var rendered: Image? {
        let renderer = ImageRenderer(content: ShareCard(content: content, template: template, showsGoalNames: showsGoalNames))
        renderer.scale = 3
        guard let cgImage = renderer.cgImage else { return nil }
        return Image(decorative: cgImage, scale: 1)
    }
}
