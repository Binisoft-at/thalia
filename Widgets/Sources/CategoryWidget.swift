import WidgetKit
import SwiftUI
import AppIntents
import BinisoftKitCore
import ThaliaCore

// v18 (WP31): the „Bereich“ widget – one category of today as a checklist (a morning routine, a training block …). Its
// setting picks the category from today's details file (`today-details-v1.json`); without a choice it shows the first with
// something open. ✓ runs the Today widget's `MarkDoneFromWidgetIntent`. The views live in Shared/WidgetViews.swift
// (`CategoryWidgetContent`), so the app's gallery shows them too.

// MARK: Setting

/// A category of today for the widget's setting – id = its key ("2.1"), shown as "2.1 Morgenroutine".
struct CategoryWidgetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bereich"
    static let defaultQuery = CategoryWidgetQuery()

    /// The category key ("2.1").
    let id: String
    /// "Morgenroutine" – empty when the details file doesn't list the category today.
    let title: String

    /// "2.1 Morgenroutine" – the key alone without a title.
    var label: String {
        guard !title.isEmpty else { return id }
        return "\(id) \(title)"
    }

    var displayRepresentation: DisplayRepresentation {
        let shown: String = label
        return DisplayRepresentation(title: "\(shown)")
    }
}

/// Today's categories from the details file, in plan order. A saved id the file doesn't list today stays chosen (by its
/// key), so a category without anything due today keeps its widget.
struct CategoryWidgetQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CategoryWidgetEntity] {
        let known: [CategoryWidgetEntity] = CategoryWidgetQuery.today()
        return identifiers.map { (id: String) -> CategoryWidgetEntity in
            known.first { $0.id == id } ?? CategoryWidgetEntity(id: id, title: "")
        }
    }

    func suggestedEntities() async throws -> [CategoryWidgetEntity] {
        CategoryWidgetQuery.today()
    }

    /// The categories the app wrote for today (titles only); none before the app's first write.
    static func today() -> [CategoryWidgetEntity] {
        let lines: [TodayDetails.CategoryLine] = WidgetBridge.readDetails()?.categories ?? []
        return lines.map { (line: TodayDetails.CategoryLine) -> CategoryWidgetEntity in
            CategoryWidgetEntity(id: line.key, title: line.title ?? "")
        }
    }
}

/// The widget's setting: which category it shows.
struct SelectCategoryIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Bereich wählen"
    static let description: IntentDescription? = IntentDescription("Welche Kategorie das Widget zeigt. Ohne Wahl zeigt es die erste mit offenen Punkten.")

    /// nil: the first category of today with something open.
    @Parameter(title: "Bereich")
    var category: CategoryWidgetEntity?

    init() {}
}

// MARK: Timeline

struct CategoryWidgetEntry: TimelineEntry {
    let date: Date
    let card: TodayDetails.CategoryCard
}

/// Like the Today widget: the app's snapshot writes reload it, one entry for now and one for midnight – then the file is
/// about yesterday and the widget shows „Neuer Tag“ until the app writes today.
struct CategoryWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CategoryWidgetEntry {
        CategoryWidgetTimeline.sampleEntry(date: Date())
    }

    func snapshot(for configuration: SelectCategoryIntent, in context: Context) async -> CategoryWidgetEntry {
        let now = Date()
        if context.isPreview {
            return CategoryWidgetTimeline.sampleEntry(date: now)
        }
        return CategoryWidgetTimeline.entry(date: now, configuration: configuration, details: CategoryWidgetTimeline.currentDetails(now: now))
    }

    func timeline(for configuration: SelectCategoryIntent, in context: Context) async -> Timeline<CategoryWidgetEntry> {
        let plan: (entries: [CategoryWidgetEntry], refresh: Date) = CategoryWidgetTimeline.plan(now: Date(), configuration: configuration)
        return Timeline(entries: plan.entries, policy: .after(plan.refresh))
    }
}

enum CategoryWidgetTimeline {
    /// Now and midnight; the next timeline a minute after midnight (the app's writes reload it before).
    static func plan(now: Date, configuration: SelectCategoryIntent) -> (entries: [CategoryWidgetEntry], refresh: Date) {
        let details: TodayDetails? = currentDetails(now: now)
        let today = DayKey(date: now)
        let midnight: Date = today.adding(days: 1).startDate()
        var entries: [CategoryWidgetEntry] = [entry(date: now, configuration: configuration, details: details)]
        if midnight > now {
            entries.append(entry(date: midnight, configuration: configuration, details: details))
        }
        return (entries, midnight.addingTimeInterval(60))
    }

    /// The card for the chosen category (or the first with something open) on the entry's day.
    static func entry(date: Date, configuration: SelectCategoryIntent, details: TodayDetails?) -> CategoryWidgetEntry {
        let chosen: CategoryWidgetEntity? = configuration.category
        let file: TodayDetails = details ?? TodayDetails()
        let card: TodayDetails.CategoryCard = file.categoryCard(key: chosen?.id, fallbackTitle: chosen?.title,
                                                                 today: DayKey(date: date))
        return CategoryWidgetEntry(date: date, card: card)
    }

    /// Made-up items for the widget picker and the placeholder („Morgenroutine“).
    static func sampleEntry(date: Date) -> CategoryWidgetEntry {
        let today = DayKey(date: date)
        let card: TodayDetails.CategoryCard = TodayDetails.categorySample(today: today).categoryCard(key: nil, today: today)
        return CategoryWidgetEntry(date: date, card: card)
    }

    /// The details as the app wrote them, with the ✓ from a widget the app hasn't applied yet – the intent writes the
    /// optimistic tick into the snapshot only, so the ticked row would otherwise stay until the app writes.
    static func currentDetails(now: Date) -> TodayDetails? {
        guard let details = WidgetBridge.readDetails() else { return nil }
        return details.markingDone(pendingMarks(now: now))
    }

    /// Ticks the app hasn't applied yet: the queue (`pending-marks.json`) and the widget's last ✓ while the app hasn't
    /// noted it as written (`markExisted` is set once it has).
    static func pendingMarks(now: Date) -> [WidgetMarkAction] {
        var marks: [WidgetMarkAction] = []
        if let folder = WidgetBridge.folder,
           let queued = SnapshotFile<[WidgetMarkAction]>(folder: folder, name: WidgetBridge.pendingFileName).read() {
            marks.append(contentsOf: queued)
        }
        if let last = WidgetBridge.readLastAction(), last.isMark, last.markExisted == nil, last.isShown(at: now),
           let itemKey = last.itemKey {
            marks.append(WidgetMarkAction(itemKey: itemKey, dayKey: last.dayKey, createdAt: last.at))
        }
        return marks
    }
}

// MARK: Widget

struct CategoryWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "thalia.category", intent: SelectCategoryIntent.self, provider: CategoryWidgetProvider()) { entry in
            CategoryWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground() }
                .widgetURL(CategoryWidgetLink.url(for: entry.card))
        }
        .configurationDisplayName("Bereich")
        .description("Eine Kategorie von heute als Liste zum Abhaken.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Reads the family WidgetKit sets and hands it to the shared view.
struct CategoryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CategoryWidgetEntry

    var body: some View {
        CategoryWidgetContent(card: entry.card, family: family)
    }
}

/// A tap outside the ✓ opens the category on „Heute“ (`thalia://category/2.1`); without a category or a plan, „Heute“.
enum CategoryWidgetLink {
    static func url(for card: TodayDetails.CategoryCard) -> URL? {
        let fallback: URL? = URL(string: "thalia://today")
        guard !card.key.isEmpty, card.state != .noPlan else { return fallback }
        var allowed: CharacterSet = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let key = card.key.addingPercentEncoding(withAllowedCharacters: allowed) else { return fallback }
        return URL(string: "thalia://category/" + key) ?? fallback
    }
}
