import SwiftUI
import SwiftData
import BinisoftKit
import ThaliaCore

/// "Tag abschließen": during the day you captured what happened; now you decide what it means.
/// 1 check the evidence · 2 fill in what's missing · 3 confirm the categories · 4 reflect.
/// Deliberate, never automatic.
struct CloseDayView: View {
    let day: DayKey
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            WeekReader(week: day.week, today: app.today) { context in
                CloseDayForm(day: day, context: context)
            }
        }
        .thaliaSheetFrame(width: 620, height: 720)
    }
}

struct CloseDayForm: View {
    let day: DayKey
    let context: WeekContext
    @Environment(AppModel.self) private var app
    @Environment(HealthService.self) private var health
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var answers: [String: String] = [:]
    /// The answers as last loaded or saved – typed text differs until it is saved (R14).
    @State private var loadedAnswers: [String: String] = [:]
    @State private var loaded = false
    @State private var overrideCategory: TrackCategory?
    /// Sheets on top of this sheet (the app-wide sheet slot is taken by this one).
    @State private var measureCode: MeasureRequest?
    @State private var sharing: ShareRequest?
    @State private var itemSheet: PlanItem?
    /// True only in the moment of closing: the celebration runs then, not when a closed day is
    /// opened again later (R72).
    @State private var justClosed = false
    /// v13: counts closings that don't celebrate – the hero gives the haptic of a celebrating one itself.
    @State private var quietCloses = 0
    /// CI only (`-DemoScreen close-day-done`): close the shown day once it appears.
    static var demoClosesOnAppear = false
    /// v19: Thalia confirms a day that was just closed (Einstellungen → Darstellung → Thalia).
    @AppStorage(BuddyPresence.storageKey) private var presence: BuddyPresence = .compact
    /// v18 (WP17): the PDF from the toolbar's ⋯ – a sheet on this sheet.
    @State private var pdf: PDFKind?
    /// Kv11: „Notiz…“ from an item's long press – a sheet on this sheet, never `app.sheet` (that would replace the closing).
    @State private var noteTarget: CloseNoteRequest?
    /// v18 (WP17): the reflection field with the keyboard – „Fertig“ above the keyboard, the step bar hides meanwhile.
    @FocusState private var focusedField: String?
    /// v18 (WP17): the step bar – the steps whose first row is on screen, the one shown as current, the taps.
    @State private var visibleSteps: Set<Int> = []
    @State private var currentStep = 0
    @State private var stepJumps = 0
    @State private var lastJump: Date = .distantPast

    private var closed: Bool { context.isClosed(day) }

    /// „Tag abschließen“ – on an iPhone „Abschluss“: next to ×, ⋯ and „Abschließen“ the long title was cut to
    /// „Tag abschließ…“ (CI run 80); the card below names the day anyway.
    private var navigationTitle: String {
        #if os(iOS)
        if sizeClass == .compact { return closed ? "Abgeschlossen" : "Abschluss" }
        #endif
        return closed ? "Tag abgeschlossen" : "Tag abschließen"
    }

    /// v11 P5.17: a day that hasn't come yet (e.g. a link `close-day:<tomorrow>`) can't be closed.
    private var isFuture: Bool { day > app.today }

    var body: some View {
        ScrollViewReader { proxy in
            form(proxy)
                .toolbar {
                    if closed {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig", action: finish)
                        }
                    } else if isFuture {
                        ToolbarItem(placement: .cancellationAction) {
                            SheetCloseButton(action: finish)
                        }
                    } else {
                        ToolbarItem(placement: .cancellationAction) {
                            // v18: „Später“ on the Mac and for VoiceOver – not to be confused with „Abschließen“;
                            // the iPhone keeps the ×.
                            SheetCloseButton(title: "Später", action: finish)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Abschließen") { close(proxy) }
                        }
                    }
                    // v18 (WP17): PDF and sharing wait in one ⋯ – the sheet starts with the closing itself.
                    ToolbarItem(placement: .primaryAction) {
                        moreMenu
                    }
                }
                // A second ⌘↩ on the Mac closes the day; once closed it finishes (R39). v11 P5.17: nothing for a future day.
                .onChange(of: app.closeRequest) { _, _ in
                    if closed || justClosed {
                        finish()
                    } else if !isFuture {
                        close(proxy)
                    }
                }
                // v18 (WP17): the four steps at the bottom – where am I, what's done, a tap jumps there.
                .safeAreaInset(edge: .bottom) {
                    stepsBar(proxy)
                }
                .sensoryFeedback(.selection, trigger: stepJumps)
                // v18 (WP17): „Fertig“ above the iPhone keyboard of the day's note.
                .modifier(CloseKeyboardBar(isActive: focusedField != nil, next: nil) { focusedField = nil })
                .sheet(item: $pdf) { kind in
                    PDFPreviewSheet(kind: kind, context: context)
                        .environment(app)
                        .toastHost(app)
                }
                .sheet(item: $noteTarget) { request in
                    QuickNoteSheet(target: request.target)
                        .thaliaLocalSheet(app)
                }
        }
    }

    /// v18 (WP17): „Tag als PDF“ and, once closed, „Tag als Bild teilen“.
    private var moreMenu: some View {
        Menu {
            Button("Tag als PDF", systemImage: "doc.richtext") {
                pdf = .day(day)
            }
            if closed {
                Button("Tag als Bild teilen", systemImage: "square.and.arrow.up") {
                    sharing = ShareRequest(content: .day(day, context: context))
                }
            }
        } label: {
            Label("Mehr", systemImage: "ellipsis")
        }
        .help("Mehr")
    }

    // MARK: Step bar (v18, WP17)

    static let stepTitles: [String] = ["Belege", "Ergänzen", "Kategorien", "Journal"]

    /// ✓ for „Belege“ when nothing is missing, „Ergänzen“ when every required item has a mark, „Kategorien“ once
    /// those are final (or the day is closed), „Journal“ with a mark, the switch or a written line.
    private var stepsDone: [Bool] {
        let blanksDone: Bool = requiredBlanks.isEmpty
        return [missingMeasures.isEmpty, blanksDone, blanksDone || closed, journalDone]
    }

    private var journalDone: Bool {
        if let journal = context.journalItem, context.mark(journal, on: day) != nil { return true }
        if answers[ReflectionQuestion.journalField] == "ja" { return true }
        let written: [String] = ReflectionQuestion.day.map { answers[$0.id] ?? "" }
        return written.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Hidden while the iPhone or iPad keyboard is up for the day's note; the Mac keeps it (no keyboard covers the form).
    @ViewBuilder
    private func stepsBar(_ proxy: ScrollViewProxy) -> some View {
        if !CloseStepsBar.hidesWhileTyping(focusedField != nil) {
            CloseStepsBar(steps: Self.stepTitles, current: currentStep, done: stepsDone) { index in
                jump(to: index, proxy: proxy)
            }
        }
    }

    private func jump(to index: Int, proxy: ScrollViewProxy) {
        currentStep = index
        lastJump = Date()
        stepJumps += 1
        withMotion(Motion.page) {
            proxy.scrollTo(CloseStepsBar.anchor(index), anchor: .top)
        }
    }

    /// The first row of a step: the bar's jump target, and it tells the bar which step is on screen.
    private func stepAnchor<Content: View>(_ content: Content, step index: Int) -> some View {
        content
            .id(CloseStepsBar.anchor(index))
            .onAppear { stepAppeared(index) }
            .onDisappear { stepDisappeared(index) }
    }

    private func stepAppeared(_ index: Int) {
        visibleSteps.insert(index)
        followScroll()
    }

    private func stepDisappeared(_ index: Int) {
        visibleSteps.remove(index)
        followScroll()
    }

    /// The topmost step on screen is the current one; right after a tap the tapped one stays.
    private func followScroll() {
        guard Date().timeIntervalSince(lastJump) > 0.8, let first = visibleSteps.min() else { return }
        currentStep = first
    }

    private func form(_ proxy: ScrollViewProxy) -> some View {
        let overall = context.score.days[day]
        let conditionals = context.openConditionals(on: day)
        let toFill: [MarkSuggestion] = context.suggestionsToFill(on: day)
        let differing: [MarkSuggestion] = context.suggestionsDiffering(on: day)
        return Form {
            heroSection(overall)

            Section {
                stepAnchor(LabeledContent(firstEvidenceTitle, value: firstEvidenceValue), step: 0)
                // v18 (WP17): only what's open stays in sight – the PH results and the met targets fold away.
                if !workResults.isEmpty {
                    DisclosureGroup("Ergebnisse (\(workResults.count))") {
                        ForEach(workResults) { block in
                            Label("\(block.task.isEmpty ? block.categoryKey : block.task): \(block.result)", systemImage: "checkmark.circle")
                                .font(.rowMeta)
                        }
                    }
                }
                ForEach(openFilledMeasures) { measure in
                    evidenceRow(measure)
                }
                if !metMeasures.isEmpty {
                    DisclosureGroup("Erreicht (\(metMeasures.count))") {
                        ForEach(metMeasures) { measure in
                            evidenceRow(measure)
                        }
                    }
                }
                // H1: on the Mac a Health value isn't missing – it comes from the iPhone.
                ForEach(healthElsewhereMeasures) { measure in
                    LabeledContent(measure.title, value: WeekContext.healthElsewhereHint)
                        .foregroundStyle(.secondary)
                }
                if !missingMeasures.isEmpty {
                    DisclosureGroup("Fehlt noch (\(missingMeasures.count)) – direkt ergänzen") {
                        ForEach(missingMeasures) { measure in
                            HStack {
                                Text(measure.title)
                                Spacer(minLength: 6)
                                MeasureInput(measure: measure, context: context, day: day)
                            }
                            .contextMenu { measureMenu(measure) }
                        }
                    }
                }
            } header: {
                // v13 (S4): the steps as numbered heads in the one section head.
                SectionHeader("1 · Belege prüfen")
            }

            Section {
                // v18 (WP17): the step's head – all open items at once, or how it stands.
                stepAnchor(stepTwoHead, step: 1)
                if !toFill.isEmpty {
                    // R12: fills only blank items; a mark set on purpose stays.
                    Button {
                        app.applySuggestions(toFill, day: day)
                    } label: {
                        Label("\(Format.count(toFill.count, "Vorschlag", "Vorschläge")) aus Messwerten übernehmen", systemImage: "wand.and.stars")
                    }
                }
                if !differing.isEmpty {
                    DisclosureGroup("Messwert weicht ab (\(differing.count))") {
                        ForEach(differing) { suggestion in
                            differingRow(suggestion)
                        }
                    }
                }
                ForEach(requiredBlanks) { item in
                    quickRow(item)
                }
                if !secondaryBlanks.isEmpty {
                    DisclosureGroup("Nebensachen offen (\(secondaryBlanks.count)) – zählen nur, wenn ausgefüllt") {
                        ForEach(secondaryBlanks) { item in
                            quickRow(item)
                        }
                    }
                }
                if !conditionals.isEmpty {
                    DisclosureGroup("Bedingte Punkte (\(conditionals.count))") {
                        ForEach(conditionals) { item in
                            quickRow(item)
                        }
                    }
                    Button {
                        app.store.settleConditionals(conditionals, occurred: [], day: day)
                    } label: {
                        Label("Situation trat nicht auf → alle „Entfällt“", systemImage: "minus.circle")
                    }
                }
                if !weeklyOpen.isEmpty {
                    DisclosureGroup("Wochenpunkte noch offen (\(weeklyOpen.count))") {
                        ForEach(weeklyOpen) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                if context.quotaProgress(item) != nil {
                                    Text(weeklyHint(item))
                                        .font(.thaliaCaption2)
                                        .foregroundStyle(.secondary)
                                }
                                quickRow(item)
                            }
                        }
                    }
                }
            } header: {
                SectionHeader("2 · Fehlendes ergänzen")
            } footer: {
                // v13 (S1): one line, the rest on "Mehr".
                InfoNote("Leer heißt „nicht erfasst“ – kein Versäumnis.",
                         detail: "Leer heißt „nicht erfasst“ – kein automatisches Versäumnis. Was dran war und nicht passiert ist, ist „Nicht erledigt“, nicht „Entfällt“. Automatische Wochenziele (z. B. Power-Hours eines Projekts) rechnet Thalia selbst.")
            }

            Section {
                let categories: [TrackCategory] = shownCategories
                if categories.isEmpty {
                    stepAnchor(Text("Keine Kategorie fällig.").foregroundStyle(Color.textSecondary), step: 2)
                }
                ForEach(categories) { category in
                    categoryRow(category, isFirst: category.key == categories.first?.key)
                }
            } header: {
                SectionHeader("3 · Kategorien bestätigen")
            } footer: {
                InfoNote("Berechnet aus den Punkten – die Hand setzt deine eigene Wertung.",
                         detail: "Berechnet: 10 × erreichte ÷ zählende Punkte. Mit der Hand setzt du deine eigene Wertung – sie ersetzt die Rechnung, die Einträge bleiben.")
            }

            Section {
                // R58: the plan's journal item is the one source; the switch only without it.
                if let journal = context.journalItem {
                    stepAnchor(journalRow(journal), step: 3)
                } else {
                    stepAnchor(journalToggle, step: 3)
                }
                ForEach(ReflectionQuestion.day) { question in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(question.question).font(.subheadline.weight(.semibold))
                        TextField(question.hint, text: binding(question.id), axis: .vertical)
                            .lineLimit(1...6)
                            .focused($focusedField, equals: question.id)
                        if let other = changedElsewhere(question.id) {
                            // v11 P5.16: typed here, changed on another device meanwhile – the own text wins unless taken.
                            HStack(spacing: 8) {
                                Label("Am anderen Gerät geändert", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.thaliaCaption.weight(.semibold))
                                    .foregroundStyle(Color.statusOrange)
                                Spacer(minLength: 6)
                                Button("Übernehmen") { takeOver(question.id, text: other) }
                                    .font(.thaliaCaption.weight(.semibold))
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                SectionHeader("4 · Journal")
            }

            Section {
                if closed {
                    finishButton
                    Button(action: reopen) {
                        Label("Tag wieder öffnen", systemImage: "lock.open")
                    }
                } else if isFuture {
                    // v11 P5.17 (KR2-16): instead of the buttons.
                    Label("Abschließen geht erst am \(day.shortLabel).", systemImage: "calendar.badge.clock")
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        close(proxy)
                    } label: {
                        Label(closeButtonTitle, systemImage: "moon.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .thaliaPrimaryAction()
                }
            }
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(navigationTitle)
        .inlineNavigationTitle()
        .onAppear {
            if CloseDayForm.demoClosesOnAppear, !closed {
                // CI "close-day-done": the closing as it looks right after „Abschließen“ (Thalia's confirmation).
                CloseDayForm.demoClosesOnAppear = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    app.closeDay(day)
                    justClosed = true
                }
            }
            guard !loaded else { return }
            answers = storedAnswers
            loadedAnswers = answers
            loaded = true
        }
        // v11 P5.16: what another device saves meanwhile – untouched fields follow, typed ones ask.
        .onChange(of: storedAnswers) { _, stored in follow(stored) }
        .onDisappear(perform: saveAnswers)
        // v18: the answers are saved when the sheet closes – swiping it away loses nothing.
        .unsavedInput(answers != loadedAnswers, in: app, guardsDismiss: false)
        // v13: every closing answers with a success haptic; a celebrating one gets it from `HeroCard` (not twice).
        .sensoryFeedback(.success, trigger: quietCloses)
        .sheet(item: $sharing) { request in
            ShareSheet(content: request.content)
                .environment(app)
                .toastHost(app)
        }
        .sheet(item: $measureCode) { request in
            MeasureSheet(code: request.code, day: request.day)
                .environment(app)
                .environment(health)
                .modelContainer(app.container)
                .toastHost(app)
        }
        .sheet(item: $itemSheet) { item in
            ItemDetailView(item: item, day: day)
                .environment(app)
                .environment(health)
                .modelContainer(app.container)
                .toastHost(app)
        }
        .sheet(item: $overrideCategory) { category in
            OverrideSheet(category: category, day: day, entry: context.score.category(category.key, on: day),
                          reason: overrideReason(category))
                .environment(app)
                .toastHost(app)
        }
    }

    private func binding(_ field: String) -> Binding<String> {
        Binding(get: { answers[field] ?? "" }, set: { answers[field] = $0 })
    }

    // MARK: Reflection from another device (v11 P5.16)

    /// The day's saved answers as the week reads them now – also what another device saved after this one opened.
    private var storedAnswers: [String: String] {
        var stored: [String: String] = [:]
        for question in ReflectionQuestion.day {
            stored[question.id] = context.reflection(scope: day.string, field: question.id)
        }
        stored[ReflectionQuestion.journalField] = context.reflection(scope: day.string, field: ReflectionQuestion.journalField)
        return stored
    }

    /// A field nobody typed in here follows the saved text silently; a typed one keeps its text (it wins on saving, as
    /// before) and shows "Am anderen Gerät geändert" (`changedElsewhere`).
    private func follow(_ stored: [String: String]) {
        guard loaded else { return }
        for (field, text) in stored where answers[field] == loadedAnswers[field] && answers[field] != text {
            answers[field] = text
            loadedAnswers[field] = text
        }
    }

    /// The other device's text when the saved one changed after this field was loaded and differs from what it shows
    /// (typed in here meanwhile, or typed and taken back).
    private func changedElsewhere(_ field: String) -> String? {
        guard loaded else { return nil }
        let typed: String = answers[field] ?? ""
        let loadedText: String = loadedAnswers[field] ?? ""
        let saved: String = context.reflection(scope: day.string, field: field)
        guard saved != loadedText, saved != typed else { return nil }
        return saved
    }

    /// "Übernehmen": the other device's text, as if loaded now.
    private func takeOver(_ field: String, text: String) {
        answers[field] = text
        loadedAnswers[field] = text
    }

    private func overrideReason(_ category: TrackCategory) -> String {
        context.overrides["\(category.key)|\(day.string)"]?.reason ?? ""
    }

    // MARK: Hero and closing (R39, R40, R72, R80)

    /// A good day that was just closed celebrates (R72).
    private func celebrates(_ overall: DayOverall?) -> Bool {
        let score: Double = overall?.score ?? 0
        return justClosed && closed && score >= 8
    }

    /// v12 (A9, S1): the calm hero in a section of its own, so the rows below don't stick to it.
    @ViewBuilder
    private func heroSection(_ overall: DayOverall?) -> some View {
        Section {
            HeroCard(title: heroTitle, subtitle: heroSubtitle, value: heroValue(overall), caption: closed ? "Tag" : "erfasst",
                     progress: heroProgress(overall), facts: dayFacts(overall),
                     celebrate: celebrates(overall))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .id("hero")
            if justClosed && closed && presence.showsBuddy {
                // v19 (Unison Buddy, CompletionFeedback): only after the closing is saved, once – the flag raised on a
                // good day (with the hero's celebration), else calm; what stayed open never counts against anyone.
                let good: Bool = celebrates(overall)
                BuddyCard(pose: good ? .cheer : .rest, title: BuddyText.dayClosedTitle,
                          message: good ? BuddyText.dayClosedGood : BuddyText.dayClosedOpen, gesture: good)
                    .transition(.opacity)
            }
        }
        Section {
            if context.isExcused(day) {
                // v8: the day doesn't count; "Typ ändern" takes it back.
                ExcusedDayCard(app: app, day: day, type: context.dayType(day))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } else {
                // v8: the day type right here – Krank / Urlaub on top.
                DayTypeMenu(app: app, day: day, current: context.dayType(day))
            }
            if showsWeekNext {
                Button(action: continueToWeek) {
                    Label("Weiter: Woche \(day.week.label) abschließen", systemImage: "arrow.right.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .thaliaPrimaryAction()
            }
            // v18 (WP17): „Tag als Bild teilen“ and „Tag als PDF“ moved into the toolbar's ⋯.
        } footer: {
            InfoNote("Tagsüber erfassen, abends bewerten.",
                     detail: "Tagsüber erfassen, was passiert. Abends bewerten, was es bedeutet.", symbol: "moon.stars")
        }
    }

    /// v11 P5.11: "Sonntag, 22. November" – no break inside the date, the year only in another year. PDF, prompt and
    /// tests keep `longLabel`.
    private var heroTitle: String {
        CloseDayForm.heroTitle(day, today: app.today)
    }

    static func heroTitle(_ day: DayKey, today: DayKey) -> String {
        // longLabel: "Sonntag, 22. November 2026".
        var text: String = day.longLabel
        let year: String = " \(day.year)"
        if day.year == today.year, text.hasSuffix(year) {
            text = String(text.dropLast(year.count))
        }
        return text.replacingOccurrences(of: "\(day.day). ", with: "\(day.day).\u{00A0}")
    }

    /// v11 P5.5: an open day says that what's still blank doesn't count – the same number as the button below.
    private var heroSubtitle: String {
        if context.isExcused(day) { return "\(context.excusedName(day)) – zählt nicht in die Wochenwertung" }
        if closed { return "Tag abgeschlossen" }
        let open: Int = isFuture ? 0 : requiredBlanks.count
        if open == 1 { return "Noch 1 offen – zählt nicht mit" }
        if open > 1 { return "Noch \(open) offen – zählen nicht mit" }
        return "Noch offen – die Wertung kommt mit dem Abschluss"
    }

    /// v11 P5.5 (KR2-19): "Tag abschließen · 3 bleiben offen" – the word of the bar below ("7 offen"), no dialog.
    private var closeButtonTitle: String {
        let open: Int = context.isExcused(day) ? 0 : requiredBlanks.count
        if open == 0 { return "Tag abschließen" }
        return open == 1 ? "Tag abschließen · 1 bleibt offen" : "Tag abschließen · \(open) bleiben offen"
    }

    private func heroValue(_ overall: DayOverall?) -> String {
        if context.isExcused(day) { return "–" }
        if closed { return Format.score(overall?.score, outOf: false) }
        return overall?.coverageText ?? "0 %"
    }

    private func heroProgress(_ overall: DayOverall?) -> Double {
        if context.isExcused(day) { return 0 }
        if closed { return (overall?.score ?? 0) / 10 }
        return overall?.coverage ?? 0
    }

    /// R40: a closed Sunday of a week that is still open leads on to the week.
    private var showsWeekNext: Bool {
        closed && day.weekday == .sunday && !context.isClosed
    }

    /// Closes the day and stays open: it scrolls up to the score and the celebration (R39).
    private func close(_ proxy: ScrollViewProxy) {
        guard !closed, !justClosed, !isFuture else { return }
        saveAnswers()
        // v13: a good day celebrates in the hero (with its haptic); every other closing gets one here.
        let celebratesNow: Bool = (context.score.days[day]?.score ?? 0) >= 8
        withMotion(Animation.snappy) { app.closeDay(day) }
        justClosed = true
        if !celebratesNow { quietCloses += 1 }
        withMotion(Animation.snappy) { proxy.scrollTo("hero", anchor: .top) }
    }

    private func finish() {
        saveAnswers()
        dismiss()
    }

    private func reopen() {
        saveAnswers()
        justClosed = false
        app.reopenDay(day)
    }

    private func continueToWeek() {
        saveAnswers()
        app.sheet = .closeWeek(day.week)
    }

    private func dayFacts(_ overall: DayOverall?) -> [(String, String)] {
        var facts: [(String, String)] = [("Typ", typeFact)]
        if let overall, overall.due > 0 { facts.append(("Punkte", "\(overall.due - overall.blank) von \(overall.due)")) }
        let totals = context.workTotals(on: day)
        if !totals.isEmpty { facts.append(("Fokus", totals.shortText)) }
        return facts
    }

    /// "2 von 3 diese Woche – heute nur markieren, …"; v8: "… · ½ krank" when sick or holiday days
    /// make the rest count half.
    private func weeklyHint(_ item: PlanItem) -> String {
        guard let quota = context.quotaProgress(item) else { return "" }
        var base: String = "\(quota.done) von \(quota.target) diese Woche"
        if quota.done < quota.target, context.quotaShare(item) > 1e-9 {
            base += " (½ \(context.excusedWord(context.excusedDayList)))"
        }
        return base + " – heute nur markieren, wenn erledigt; Fehlendes zählt erst am Wochenende."
    }

    /// "Arbeitstag" · "Tag"; v8: "Krank – zählt nicht".
    private var typeFact: String {
        let type: String = context.dayType(day)
        if context.isExcused(day) { return "\(context.excusedName(day)) – zählt nicht" }
        return type.isEmpty ? "Tag" : type
    }

    /// "28 PH × 50 min = 23 h 20 min netto" · "Arbeitsfrei – keine PH nötig" (v11 P5.9) · "keine".
    /// Kv12 wave 2: with power-hours off („Mein Tracking“) and none entered, the step starts with the day's measurements.
    private var showsPowerHours: Bool {
        context.tracking.usesPowerHours || !context.workTotals(on: day).isEmpty
    }

    private var firstEvidenceTitle: String {
        showsPowerHours ? "Power-Hours" : "Messwerte heute"
    }

    private var firstEvidenceValue: String {
        showsPowerHours ? workText : "\(dayMeasures.count)"
    }

    private var workText: String {
        let totals = context.workTotals(on: day)
        if !totals.isEmpty { return totals.explanation }
        return DayTypes.isWorkFree(context.dayType(day)) ? "Arbeitsfrei – keine PH nötig" : "keine"
    }

    private var dayMeasures: [MeasureDefinition] {
        context.measures.filter { context.applies($0, on: day) && $0.record?.period == .day }
    }

    /// V9.1: what's there is shown, what's missing waits folded away.
    private var filledMeasures: [MeasureDefinition] { dayMeasures.filter { context.dayValue($0, on: day) != nil } }
    /// v18 (WP17): filled and on target – folded into „Erreicht“.
    private var metMeasures: [MeasureDefinition] {
        filledMeasures.filter { targetMet($0, value: context.dayValue($0, on: day)) == true }
    }
    /// v18 (WP17): filled, but missed or without a target – stays in sight.
    private var openFilledMeasures: [MeasureDefinition] {
        filledMeasures.filter { targetMet($0, value: context.dayValue($0, on: day)) != true }
    }

    /// v18 (WP17): the day's PH blocks with a result – folded into „Ergebnisse“.
    private var workResults: [WorkBlock] { context.work(on: day).filter { !$0.result.isEmpty } }

    /// The categories with a score or something due, in the goals' order.
    private var shownCategories: [TrackCategory] {
        var shown: [TrackCategory] = []
        for goal in context.goals {
            for category in context.categories(of: goal) {
                let entry: CategoryDay = context.score.category(category.key, on: day)
                if entry.score != nil || entry.due > 0 { shown.append(category) }
            }
        }
        return shown
    }

    /// A category with its score and the hand for the own score; the first one is the bar's target for step 3.
    @ViewBuilder
    private func categoryRow(_ category: TrackCategory, isFirst: Bool) -> some View {
        if isFirst {
            stepAnchor(categoryContent(category), step: 2)
        } else {
            categoryContent(category)
        }
    }

    private func categoryContent(_ category: TrackCategory) -> some View {
        let entry: CategoryDay = context.score.category(category.key, on: day)
        return HStack {
            KeyBadge(key: category.key)
            Text(category.title).thaliaLineLimit(1)
            Spacer()
            if entry.knockedOut {
                Text("Null-Regel").font(.badgeLabel).foregroundStyle(Color.statusOrange)
            }
            if entry.overridden, let calculated = entry.calculated {
                Text("statt \(Format.score(calculated))").font(.rowMeta).foregroundStyle(.secondary)
            }
            // v13: the score as a metric that rolls when it changes.
            Text(Format.score(entry.score, outOf: false))
                .font(.metricInline)
                .contentTransition(.numericText())
            Button {
                overrideCategory = category
            } label: {
                Image(systemName: entry.overridden ? "hand.raised.fill" : "hand.raised")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Eigene Wertung für \(category.title)")
        }
        // Kv11: the own score and „Notiz…“ (a day note „Titel: …“, as on Today's category head) on a long press.
        .contextMenu { categoryMenu(category) }
    }

    /// Kv11: a category's long press in the closing – both sheets open on top of it.
    @ViewBuilder
    private func categoryMenu(_ category: TrackCategory) -> some View {
        Button("Eigene Wertung…", systemImage: "hand.raised") {
            overrideCategory = category
        }
        Button("Notiz…", systemImage: "note.text") {
            noteTarget = CloseNoteRequest(target: .topic(title: category.title, day: day))
        }
    }

    /// v18 (WP17): the head of step 2 – „Alle n offenen auf einmal …“ (with Widerrufen in the toast) from two open
    /// items on, else how it stands. Always one row: the step bar jumps here.
    @ViewBuilder
    private var stepTwoHead: some View {
        let open: [PlanItem] = context.tickable(requiredBlanks, on: day)
        if requiredBlanks.isEmpty && context.isExcused(day) {
            // v8: nothing is due on a sick or holiday day.
            Label("\(context.excusedName(day)) – nichts ist fällig.", systemImage: DayTypes.symbol(for: context.dayType(day)))
                .foregroundStyle(.secondary)
        } else if requiredBlanks.isEmpty {
            Label("Alle Pflichtpunkte haben einen Eintrag.", systemImage: "checkmark.seal")
                .foregroundStyle(.secondary)
        } else if open.count >= 2 {
            QuickAllMenu(items: open, day: day, context: context, scope: day.shortLabel,
                         title: "Alle \(open.count) offenen auf einmal …")
        } else {
            Label(openText, systemImage: "circle.dashed")
                .foregroundStyle(.secondary)
        }
    }

    /// "Noch 1 Pflichtpunkt offen." · "Noch 3 Pflichtpunkte offen."
    private var openText: String {
        let count: Int = requiredBlanks.count
        return count == 1 ? "Noch 1 Pflichtpunkt offen." : "Noch \(count) Pflichtpunkte offen."
    }

    /// Without a journal item in the plan: the switch "Ins Journal eingetragen".
    private var journalToggle: some View {
        Toggle(isOn: Binding(get: { answers[ReflectionQuestion.journalField] == "ja" },
                             set: { answers[ReflectionQuestion.journalField] = $0 ? "ja" : "nein" })) {
            Label("Ins Journal eingetragen", systemImage: "book.closed")
        }
    }

    /// H1: only what this device can fill in counts as missing.
    private var missingMeasures: [MeasureDefinition] { dayMeasures.filter { context.countsAsMissing($0, on: day) } }
    private var healthElsewhereMeasures: [MeasureDefinition] {
        // HEALTHSHARE: not on a day the iPhone shares – then it counts as missing, as there (§1.4.7).
        dayMeasures.filter { context.dayValue($0, on: day) == nil && context.isHealthElsewhere($0, on: day) }
    }

    private var requiredBlanks: [PlanItem] { context.blanks(on: day).filter { !$0.isSecondary } }
    private var secondaryBlanks: [PlanItem] { context.blanks(on: day).filter(\.isSecondary) }
    /// V9.2: n×/week items still short – shown for completeness.
    private var weeklyOpen: [PlanItem] { context.openWeekly(on: day) }

    private func evidenceRow(_ measure: MeasureDefinition) -> some View {
        let value: Double? = context.dayValue(measure, on: day)
        return Button {
            measureCode = MeasureRequest(code: measure.code, day: day)
        } label: {
            LabeledContent(measure.title) {
                HStack(spacing: 6) {
                    Text(value.map { Format.measure($0, unit: measure.record?.isWork == true ? "PH" : measure.unit) } ?? "–")
                    targetState(measure, value: value)
                }
                .monospacedDigit()
            }
        }
        .buttonStyle(.plain)
        // Kv11: „Notiz…“ on a long press, as on Today.
        .contextMenu { measureMenu(measure) }
    }

    /// Kv11: a measure's long press in the closing – the value sheet and a day note „Titel: …“, both on top of it.
    @ViewBuilder
    private func measureMenu(_ measure: MeasureDefinition) -> some View {
        Button("Wert eintragen…", systemImage: "square.and.pencil") {
            measureCode = MeasureRequest(code: measure.code, day: day)
        }
        Button("Notiz…", systemImage: "note.text") {
            noteTarget = CloseNoteRequest(target: .topic(title: measure.title, day: day))
        }
    }

    /// R66: a met target shows its check; a missed one its own symbol and "nicht erreicht · Ziel ≤ 23:00" (v19, was „verfehlt“).
    @ViewBuilder
    private func targetState(_ measure: MeasureDefinition, value: Double?) -> some View {
        switch targetMet(measure, value: value) {
        case true?:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.statusGreen)
                .accessibilityLabel("erreicht")
        case false?:
            Label(missedText(measure), systemImage: "xmark.circle")
                .font(.thaliaCaption.weight(.semibold))
                .foregroundStyle(Optional(Mark.missed).textColor)
                .accessibilityLabel(missedSpoken(measure))
        case nil:
            EmptyView()
        }
    }

    private func targetMet(_ measure: MeasureDefinition, value: Double?) -> Bool? {
        guard let record = measure.record else { return nil }
        return Measures.isMet(record, value: value)
    }

    /// "≤ 23:00", empty without a target.
    private func targetLabel(_ measure: MeasureDefinition) -> String {
        measure.record?.target?.label ?? ""
    }

    /// "nicht erreicht · Ziel ≤ 23:00".
    private func missedText(_ measure: MeasureDefinition) -> String {
        let goal: String = targetLabel(measure)
        return goal.isEmpty ? "nicht erreicht" : "nicht erreicht · Ziel \(goal)"
    }

    /// VoiceOver: "nicht erreicht, Ziel ≤ 23:00".
    private func missedSpoken(_ measure: MeasureDefinition) -> String {
        let goal: String = targetLabel(measure)
        return goal.isEmpty ? "nicht erreicht" : "nicht erreicht, Ziel \(goal)"
    }

    /// v13: one primary action per sheet – after a Sunday "Weiter: Woche … abschließen" is it, "Fertig" steps back.
    @ViewBuilder
    private var finishButton: some View {
        let button = Button(action: finish) {
            Label("Fertig", systemImage: "checkmark")
                .frame(maxWidth: .infinity)
        }
        if showsWeekNext {
            button.thaliaSecondaryAction()
        } else {
            button.thaliaPrimaryAction()
        }
    }

    /// R58: the journal item with its marks, like on Today.
    private func journalRow(_ item: PlanItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(item.title, systemImage: "book.closed")
            MarkBar(mark: context.mark(item, on: day), options: context.options(item, on: day),
                    suggestion: context.suggestion(item, on: day), isProgress: item.schedule == .progress) {
                app.setMark($0, item: item, day: day)
            }
        }
        .padding(.vertical, 2)
        // v18 (WP17): one VoiceOver stop – the marks as actions. Kv11: „Notiz…“ on a long press.
        .modifier(voiceOverRow(item))
        .contextMenu { itemMenu(item) }
    }

    /// R12: "Fahrrad fahren: Teilweise → Erledigt" with "Übernehmen".
    private func differingRow(_ suggestion: MarkSuggestion) -> some View {
        let isProgress: Bool = suggestion.item.schedule == .progress
        let current: String = suggestion.current.map { $0.label(progress: isProgress) } ?? "nicht erfasst"
        let proposed: String = suggestion.mark.label(progress: isProgress)
        return HStack(spacing: 8) {
            Text("\(suggestion.item.title): \(current) → \(proposed)")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button("Übernehmen") {
                app.setMark(suggestion.mark, item: suggestion.item, day: day)
            }
            .buttonStyle(.borderless)
        }
        // Kv11: „Notiz…“ on a long press.
        .contextMenu { itemMenu(suggestion.item) }
    }

    /// An open item with its marks as direct buttons; the title opens the details. Wide rows
    /// (≥ 640 pt) keep the buttons on the right like Today (R61).
    private func quickRow(_ item: PlanItem) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                quickTitle(item)
                    .frame(minWidth: 0, idealWidth: 300, maxWidth: .infinity, alignment: .leading)
                quickMarks(item, compact: true)
                    .frame(width: 300)
            }
            .frame(minWidth: 640)
            VStack(alignment: .leading, spacing: 6) {
                quickTitle(item)
                quickMarks(item, compact: false)
            }
        }
        .padding(.vertical, 2)
        // v18 (WP17): one VoiceOver stop per item – title, mark and details, the marks as actions.
        .modifier(voiceOverRow(item))
        // Kv11: the marks, „Notiz…“ right after them, the details.
        .contextMenu { itemMenu(item) }
    }

    /// v18 (WP17): the row for VoiceOver (`MarkRowAccessibility`); a double-tap opens the details.
    private func voiceOverRow(_ item: PlanItem) -> MarkRowAccessibility {
        MarkRowAccessibility(title: item.title, mark: context.mark(item, on: day), options: context.options(item, on: day),
                             isProgress: item.schedule == .progress, detail: spokenDetail(item),
                             onDetails: { itemSheet = item },
                             set: { (value: Mark?) in app.setMark(value, item: item, day: day) })
    }

    /// "2 von 3 diese Woche, Notiz: …" – what the row shows beside the title and marks.
    private func spokenDetail(_ item: PlanItem) -> String {
        var parts: [String] = []
        if let quota = context.quotaProgress(item) { parts.append("\(quota.done) von \(quota.target) diese Woche") }
        let note: String = context.markNote(item, on: day)
        if !note.isEmpty { parts.append(note) }
        return parts.joined(separator: ", ")
    }

    /// Kv11: an item's long press in the closing – the marks, „Notiz…“ right after them, the details. Both sheets open
    /// on top of the closing, which stays.
    @ViewBuilder
    private func itemMenu(_ item: PlanItem) -> some View {
        let options: [Mark] = context.options(item, on: day)
        if !options.isEmpty {
            MarkMenu(current: context.mark(item, on: day), options: options) { app.setMark($0, item: item, day: day) }
            Divider()
        }
        Button(context.markNote(item, on: day).isEmpty ? "Notiz…" : "Notiz bearbeiten…", systemImage: "note.text") {
            noteTarget = CloseNoteRequest(target: .item(item, day))
        }
        Button("Details…", systemImage: "info.circle") { itemSheet = item }
    }

    private func quickTitle(_ item: PlanItem) -> some View {
        Button {
            itemSheet = item
        } label: {
            HStack(spacing: 6) {
                KeyBadge(key: item.categoryKey)
                Text(item.title)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func quickMarks(_ item: PlanItem, compact: Bool) -> some View {
        MarkBar(mark: context.mark(item, on: day), options: context.options(item, on: day),
                suggestion: context.suggestion(item, on: day), isProgress: item.schedule == .progress, compact: compact) {
            app.setMark($0, item: item, day: day)
        }
    }

    private func saveAnswers() {
        guard loaded, answers != loadedAnswers else { return }
        for (field, text) in answers where text != loadedAnswers[field] {
            app.store.setReflection(scope: day.string, field: field, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        loadedAnswers = answers
    }
}

struct MeasureRequest: Identifiable {
    let code: String
    let day: DayKey
    var id: String { "\(code)|\(day.string)" }
}

/// The person's own score for a category on a day.
struct OverrideSheet: View {
    let category: TrackCategory
    let day: DayKey
    let entry: CategoryDay
    @State var reason: String
    @State private var score: Double = 0
    /// The reason as stored when the sheet opened – "Widerrufen" brings it back (v11 P5.8).
    private let storedReason: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    init(category: TrackCategory, day: DayKey, entry: CategoryDay, reason: String) {
        self.category = category
        self.day = day
        self.entry = entry
        storedReason = reason
        _reason = State(initialValue: reason)
        _score = State(initialValue: entry.score ?? 5)
    }

    /// v11 P5.8: removing the own score offers "Widerrufen" – a new record with the old score and reason.
    private func removeOverride() {
        let store: TrackerStore = app.store
        let key: String = category.key
        let target: DayKey = day
        let oldScore: Double? = entry.overridden ? entry.score : nil
        let oldReason: String = storedReason
        store.setOverride(categoryKey: key, day: target, score: nil, reason: "")
        if let oldScore {
            app.toasts.show("\(key): eigene Wertung entfernt", symbol: "trash") {
                store.setOverride(categoryKey: key, day: target, score: oldScore, reason: oldReason)
            }
        }
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Berechnet", value: Format.score(entry.overridden ? entry.calculated : entry.score, outOf: true))
                    Stepper(value: $score, in: 0...10, step: 0.5) {
                        LabeledContent("Eigene Wertung", value: Format.score(score) + "/10")
                    }
                    TextField("Grund (z. B. persönliche Null-Regel)", text: $reason, axis: .vertical)
                } footer: {
                    InfoNote("Deine Wertung ersetzt die Rechnung, nicht die Einträge.",
                             detail: "Subjektive Urteile gehören dir. Objektive Daten schlagen nur vor – die Einträge selbst bleiben unverändert.")
                }
                if entry.overridden {
                    Section {
                        Button("Eigene Wertung entfernen", role: .destructive, action: removeOverride)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("\(category.key) \(category.title)")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton(isDirty: false) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        app.store.setOverride(categoryKey: category.key, day: day, score: score, reason: reason)
                        dismiss()
                    }
                    .keyboardShortcut("s", modifiers: .command)
                }
            }
        }
        .thaliaSheetFrame(width: 440, height: 320)
    }
}

// MARK: Closing steps (v18, WP17)

/// v18 (WP17): the steps of a closing in a glass capsule at the bottom – ✓ for a done step, the current one filled in
/// the accent, a tap jumps there (the form scrolls with its `ScrollViewReader`). Where the words don't fit, only the
/// current step keeps its word.
struct CloseStepsBar: View {
    let steps: [String]
    let current: Int
    /// ✓ per step; a missing entry counts as open.
    let done: [Bool]
    let jump: (Int) -> Void

    init(steps: [String], current: Int, done: [Bool] = [], jump: @escaping (Int) -> Void) {
        self.steps = steps
        self.current = current
        self.done = done
        self.jump = jump
    }

    /// The scroll id of a step's first row.
    static func anchor(_ index: Int) -> String { "close-step-\(index)" }

    /// iPhone and iPad: the bar steps aside while a closing's text field has the keyboard. The Mac keeps it – no
    /// keyboard covers the form there, and the form doesn't jump on every click into a field.
    static func hidesWhileTyping(_ isTyping: Bool) -> Bool {
        #if os(iOS)
        return isTyping
        #else
        return false
        #endif
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips(showsAllTitles: true)
            chips(showsAllTitles: false)
        }
        .padding(Space.xs)
        .floatingGlass(cornerRadius: 22)
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.xs)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func chips(showsAllTitles: Bool) -> some View {
        HStack(spacing: Space.xxs) {
            ForEach(Array(steps.indices), id: \.self) { index in
                chip(index, showsTitle: showsAllTitles || index == current)
            }
        }
        .fixedSize()
    }

    private func chip(_ index: Int, showsTitle: Bool) -> some View {
        let title: String = steps[index]
        let isCurrent: Bool = index == current
        let isDone: Bool = index < done.count && done[index]
        let state: String = isDone ? "erledigt" : "offen"
        return Button {
            jump(index)
        } label: {
            CloseStepChip(number: index + 1, title: title, isCurrent: isCurrent, isDone: isDone, showsTitle: showsTitle)
        }
        .buttonStyle(.thaliaPress(scale: PressScale.small))
        .accessibilityLabel("Schritt \(index + 1) von \(steps.count): \(title)")
        .accessibilityValue(state)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .help(title)
    }
}

/// One step: number or ✓ in a small circle, the word beside it.
private struct CloseStepChip: View {
    let number: Int
    let title: String
    let isCurrent: Bool
    let isDone: Bool
    let showsTitle: Bool
    @ScaledMetric(relativeTo: .caption2) private var badge: CGFloat = 20

    init(number: Int, title: String, isCurrent: Bool, isDone: Bool, showsTitle: Bool) {
        self.number = number
        self.title = title
        self.isCurrent = isCurrent
        self.isDone = isDone
        self.showsTitle = showsTitle
    }

    /// White on the accent for the current step; the done ✓ in green; open steps secondary.
    private var badgeFill: Color {
        if isCurrent { return Color.white.opacity(0.25) }
        if isDone { return Color.statusGreen.opacity(0.16) }
        return Color.primary.opacity(0.08)
    }

    private var badgeInk: Color {
        if isCurrent { return Color.white }
        if isDone { return Color.statusGreen }
        return Color.textSecondary
    }

    private var titleInk: Color {
        if isCurrent { return Color.white }
        return isDone ? Color.primary : Color.textSecondary
    }

    private var chipFill: Color {
        isCurrent ? Color.accentFill : Color.clear
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            ZStack {
                Circle()
                    .fill(badgeFill)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.badgeLabel.weight(.bold))
                        .foregroundStyle(badgeInk)
                } else {
                    Text(String(number))
                        .font(.badgeLabel)
                        .monospacedDigit()
                        .foregroundStyle(badgeInk)
                }
            }
            .frame(width: badge, height: badge)
            if showsTitle {
                Text(title)
                    .font(.badgeLabel)
                    .foregroundStyle(titleInk)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.leading, Space.xs)
        .padding(.trailing, showsTitle ? Space.s : Space.xs)
        .padding(.vertical, Space.xs)
        .background(chipFill, in: .capsule)
        .contentShape(.capsule)
    }
}

/// Kv11: a quick note opened inside a closing – a sheet on top of it (`QuickNoteSheet`), never through `app.sheet`,
/// which would replace the closing.
struct CloseNoteRequest: Identifiable {
    let target: QuickNoteTarget
    var id: String { target.id }
}

/// v18 (WP17): iPhone and iPad – above the keyboard of a closing's text fields „Weiter“ to the next question (when
/// there is one) and „Fertig“. Only while one of those fields has the focus, so other fields keep their own bar. The
/// Mac has Tab.
struct CloseKeyboardBar: ViewModifier {
    let isActive: Bool
    let next: (() -> Void)?
    let done: () -> Void

    init(isActive: Bool, next: (() -> Void)?, done: @escaping () -> Void) {
        self.isActive = isActive
        self.next = next
        self.done = done
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if isActive {
                        Spacer()
                        if let next {
                            Button("Weiter", action: next)
                        }
                        Button("Fertig", action: done)
                            .fontWeight(.semibold)
                    }
                }
            }
        #else
        content
        #endif
    }
}
