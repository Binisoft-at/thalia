import Foundation

/// v18 (WP20): a link into Thalia, `thalia://<name>/<argument>` – from widgets, reminders, Shortcuts, other apps or the
/// browser. The app turns one into the route name it already understands (`destination`, `AppModel.route`).
///
/// - `thalia://today` – Heute, today
/// - `thalia://day/2026-12-21` – Heute on that day
/// - `thalia://week` (this week) · `thalia://week/2026-W52` – Woche
/// - `thalia://goal/3` – the page of annual goal 3 (`thalia://goal` alone: Ziele)
/// - `thalia://category/1.2` – Heute today on the page of category 1.2 · `thalia://category/1.2/2026-12-21` – on that day
/// - `thalia://review` – Rückblick
/// - `thalia://close-day` · `thalia://close-day/2026-12-21` – Tag abschließen
/// - `thalia://close-week` · `thalia://close-week/2026-W52` – Woche abschließen
/// - `thalia://capture` (Erfassen) · `thalia://capture/expense|note|measure|work` – one of its sheets
/// - `thalia://focus`, `thalia://glance` – Fokus, Heute im Blick
/// - `thalia://settings` · `thalia://settings/widgets` – Einstellungen, one of its pages
///
/// Every other name is `.legacy` – the names of earlier versions keep working (`thalia://work`, `thalia://expense`,
/// `thalia://goals` …), an argument after a slash goes along (`thalia://past-import/2026-W47` → "past-import:2026-W47").
/// A known name with an argument that doesn't fit (`thalia://day/morgen`) gives nil.
///
/// v18 (WP30): also the place Handoff carries from one device to the other (`isPlace`, `title(categoryTitle:)`).
public enum ThaliaRoute: Equatable, Sendable {
    case today
    case day(DayKey)
    case week(WeekKey)
    case goal(String)
    /// v18 (WP30): a category's page on Heute – on a day, or today (nil).
    case category(String, DayKey?)
    /// v18 (WP30): Rückblick.
    case review
    case closeDay(DayKey?)
    case closeWeek(WeekKey?)
    case capture(String)
    case focus
    case glance
    case settings(String?)
    case legacy(String)

    /// The URL scheme (`AppInfo.urlScheme` in the app).
    public static let scheme = "thalia"

    /// What `thalia://capture/<kind>` can open.
    public static let captureKinds: [String] = ["expense", "note", "measure", "work"]

    /// nil for another scheme or a known name whose argument doesn't fit.
    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              (components.scheme ?? "").lowercased() == ThaliaRoute.scheme else { return nil }
        let host: String = (components.host ?? "").lowercased()
        let parts: [String] = components.path.split(separator: "/").map { String($0) }.filter { !$0.isEmpty }
        let name: String
        let arguments: [String]
        if host.isEmpty {
            // "thalia:today" or "thalia:close-day:2026-11-16" (no "//"): the name is the path.
            name = (parts.first ?? "").lowercased()
            arguments = Array(parts.dropFirst())
        } else {
            name = host
            arguments = parts
        }
        guard let route = ThaliaRoute.make(name: name, arguments: arguments) else { return nil }
        self = route
    }

    /// The route for a name and its arguments (most names read only the first); nil when an argument doesn't fit a
    /// known name.
    static func make(name: String, arguments: [String]) -> ThaliaRoute? {
        let given: String? = arguments.first.flatMap { $0.isEmpty ? nil : $0 }
        switch name {
        case "today":
            return .today
        case "day":
            guard let given else { return .today }
            guard let day = DayKey(given) else { return nil }
            return .day(day)
        case "week":
            guard let given else { return .legacy("week") }
            guard let week = WeekKey(given) else { return nil }
            return .week(week)
        case "goal":
            guard let given else { return .legacy("goals") }
            guard ThaliaRoute.isGoalKey(given) else { return nil }
            return .goal(given)
        case "close-day":
            guard let given else { return .closeDay(nil) }
            guard let day = DayKey(given) else { return nil }
            return .closeDay(day)
        case "close-week":
            guard let given else { return .closeWeek(nil) }
            guard let week = WeekKey(given) else { return nil }
            return .closeWeek(week)
        case "capture":
            guard let given else { return .legacy("create") }
            let kind: String = given.lowercased()
            guard ThaliaRoute.captureKinds.contains(kind) else { return nil }
            return .capture(kind)
        case "category":
            // Without a key: the old name (Heute today).
            guard let given else { return .legacy("category") }
            guard ThaliaRoute.isCategoryKey(given) else { return nil }
            guard arguments.count > 1, !arguments[1].isEmpty else { return .category(given, nil) }
            guard let day = DayKey(arguments[1]) else { return nil }
            return .category(given, day)
        case "review":
            return .review
        case "focus":
            return .focus
        case "glance":
            return .glance
        case "settings":
            guard let given else { return .settings(nil) }
            guard ThaliaRoute.isPageName(given) else { return nil }
            return .settings(given.lowercased())
        default:
            guard let given else { return .legacy(name) }
            return .legacy(name + ":" + given)
        }
    }

    /// An annual goal's key: "3", "10" – letters and digits, at most 8.
    static func isGoalKey(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 8 && text.allSatisfy { $0.isLetter || $0.isNumber }
    }

    /// v18 (WP30): a category's key: "1.2", "10.3" – letters, digits, ".", "-" and "_", at most 32.
    static func isCategoryKey(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 32 && text.allSatisfy { character in
            character.isLetter || character.isNumber || character == "." || character == "-" || character == "_"
        }
    }

    /// A settings page: "widgets", "backups" – letters, digits and "-", at most 32.
    static func isPageName(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 32 && text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    /// The route name the app understands: "day:2026-12-21", "close-week", "capture:note", "goal:3" …
    public var destination: String {
        switch self {
        case .today:
            return "today"
        case .day(let day):
            return "day:" + day.string
        case .week(let week):
            return "week:" + week.string
        case .goal(let key):
            return "goal:" + key
        case .category(let key, let day):
            // "category:1.2" (as Spotlight's „Kategorie öffnen“), "category:1.2/2026-12-21" on a day.
            guard let day else { return "category:" + key }
            return "category:" + key + "/" + day.string
        case .review:
            return "review"
        case .closeDay(let day):
            guard let day else { return "close-day" }
            return "close-day:" + day.string
        case .closeWeek(let week):
            guard let week else { return "close-week" }
            return "close-week:" + week.string
        case .capture(let kind):
            return "capture:" + kind
        case .focus:
            return "focus"
        case .glance:
            return "glance"
        case .settings(let page):
            guard let page else { return "settings" }
            return "settings:" + page
        case .legacy(let name):
            return name
        }
    }

    /// The link: "thalia://day/2026-12-21", "thalia://close-day".
    public var urlString: String {
        let name: String = destination
        guard let colon = name.firstIndex(of: ":") else { return ThaliaRoute.scheme + "://" + name }
        let head: String = String(name[..<colon])
        let tail: String = String(name[name.index(after: colon)...])
        return ThaliaRoute.scheme + "://" + head + "/" + tail
    }

    public var url: URL? { URL(string: urlString) }

    // MARK: v18 (WP30) – Handoff

    /// A place one looks at – Heute (a day, a category's page), Woche, Ziele (a goal), Rückblick. Handoff carries only
    /// these; closing, capturing, settings and the other names open sheets or windows and never travel.
    public var isPlace: Bool {
        switch self {
        case .today, .day, .week, .goal, .category, .review:
            return true
        case .legacy(let name):
            return name == "goals" || name == "week"
        case .closeDay, .closeWeek, .capture, .focus, .glance, .settings:
            return false
        }
    }

    /// The place's German title, as Handoff shows it on the other device: „Heute“, „Di, 22. Dez.“, „KW 51“,
    /// „1.2 Training“ (the category's title is passed in; „Kategorie 1.2“ without one, „· Di, 22. Dez.“ on another
    /// day), „Ziel 3“, „Rückblick“.
    public func title(categoryTitle: String = "") -> String {
        switch self {
        case .today:
            return "Heute"
        case .day(let day):
            return day.shortLabel
        case .week(let week):
            return "KW \(week.week)"
        case .goal(let key):
            return "Ziel " + key
        case .category(let key, let day):
            let name: String = categoryTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let head: String = name.isEmpty ? "Kategorie " + key : key + " " + name
            guard let day else { return head }
            return head + " · " + day.shortLabel
        case .review:
            return "Rückblick"
        case .closeDay(let day):
            guard let day else { return "Tag abschließen" }
            return "Tag abschließen · " + day.shortLabel
        case .closeWeek(let week):
            guard let week else { return "Woche abschließen" }
            return "Woche abschließen · KW \(week.week)"
        case .capture:
            return "Erfassen"
        case .focus:
            return "Fokus"
        case .glance:
            return "Heute im Blick"
        case .settings:
            return "Einstellungen"
        case .legacy(let name):
            switch name {
            case "goals": return "Ziele"
            case "week": return "Woche"
            default: return "Thalia"
            }
        }
    }
}
