import Foundation
import Testing
@testable import ThaliaCore

/// v18 (WP30): the place Handoff carries between iPhone, iPad and Mac – every place goes to a thalia:// link and back,
/// its German title, and what is not a place or not a link.
@Suite("v18 Handoff places")
struct HandoffRouteTests {
    func handoffRoute(_ text: String) -> ThaliaRoute? {
        guard let url = URL(string: text) else { return nil }
        return ThaliaRoute(url: url)
    }

    let day = DayKey(year: 2026, month: 12, day: 22)
    let week = WeekKey(year: 2026, week: 51)

    @Test func everyPlaceGoesRoundTrip() {
        let places: [ThaliaRoute] = [
            .today, .day(day), .week(week), .category("1.2", nil), .category("1.2", day), .category("10.3", day),
            .goal("3"), .goal("10"), .review, .legacy("goals"), .legacy("week"),
        ]
        for place in places {
            #expect(place.isPlace, "\(place.urlString)")
            let back: ThaliaRoute? = place.url.flatMap { ThaliaRoute(url: $0) }
            #expect(back == place, "\(place.urlString)")
            // The text the activity carries (userInfo "url") reads back the same way.
            #expect(handoffRoute(place.urlString) == place, "\(place.urlString)")
        }
    }

    @Test func links() {
        #expect(ThaliaRoute.today.urlString == "thalia://today")
        #expect(ThaliaRoute.day(day).urlString == "thalia://day/2026-12-22")
        #expect(ThaliaRoute.week(week).urlString == "thalia://week/2026-W51")
        #expect(ThaliaRoute.category("2.1", nil).urlString == "thalia://category/2.1")
        #expect(ThaliaRoute.category("2.1", day).urlString == "thalia://category/2.1/2026-12-22")
        #expect(ThaliaRoute.goal("3").urlString == "thalia://goal/3")
        #expect(ThaliaRoute.review.urlString == "thalia://review")
    }

    @Test func destinationsTheAppRoutes() {
        // "category:1.2" is the name Spotlight's „Kategorie öffnen“ already uses.
        #expect(ThaliaRoute.category("1.2", nil).destination == "category:1.2")
        #expect(ThaliaRoute.category("1.2", day).destination == "category:1.2/2026-12-22")
        #expect(ThaliaRoute.review.destination == "review")
    }

    @Test func categoryLinks() {
        #expect(handoffRoute("thalia://category/1.2") == .category("1.2", nil))
        #expect(handoffRoute("thalia://category/1.2/") == .category("1.2", nil))
        #expect(handoffRoute("thalia://category/1.2/2026-12-22") == .category("1.2", day))
        #expect(handoffRoute("thalia://category/A-1_b") == .category("A-1_b", nil))
        // Without a key: the old name, Heute today.
        #expect(handoffRoute("thalia://category") == .legacy("category"))
        #expect(handoffRoute("THALIA://Category/1.2") == .category("1.2", nil))
    }

    @Test func categoryKeys() {
        #expect(ThaliaRoute.isCategoryKey("1.2"))
        #expect(ThaliaRoute.isCategoryKey("10.3"))
        #expect(ThaliaRoute.isCategoryKey("A-1_b"))
        #expect(ThaliaRoute.isCategoryKey("Ü1"))
        #expect(!ThaliaRoute.isCategoryKey(""))
        #expect(!ThaliaRoute.isCategoryKey("1 2"))
        #expect(!ThaliaRoute.isCategoryKey("1,2"))
        #expect(!ThaliaRoute.isCategoryKey("1:2"))
        #expect(!ThaliaRoute.isCategoryKey(String(repeating: "1", count: 33)))
    }

    @Test func reviewLink() {
        #expect(handoffRoute("thalia://review") == .review)
        #expect(handoffRoute("thalia:review") == .review)
    }

    @Test func titles() {
        #expect(ThaliaRoute.today.title() == "Heute")
        #expect(ThaliaRoute.day(day).title() == "Di, 22. Dez.")
        #expect(ThaliaRoute.week(week).title() == "KW 51")
        #expect(ThaliaRoute.category("1.2", nil).title(categoryTitle: "Training") == "1.2 Training")
        #expect(ThaliaRoute.category("1.2", day).title(categoryTitle: "Training") == "1.2 Training · Di, 22. Dez.")
        #expect(ThaliaRoute.category("1.2", nil).title() == "Kategorie 1.2")
        #expect(ThaliaRoute.category("1.2", nil).title(categoryTitle: "  ") == "Kategorie 1.2")
        #expect(ThaliaRoute.goal("3").title() == "Ziel 3")
        #expect(ThaliaRoute.review.title() == "Rückblick")
        #expect(ThaliaRoute.legacy("goals").title() == "Ziele")
        #expect(ThaliaRoute.legacy("week").title() == "Woche")
    }

    @Test func titlesOfWhatIsNoPlace() {
        #expect(ThaliaRoute.closeDay(nil).title() == "Tag abschließen")
        #expect(ThaliaRoute.closeDay(day).title() == "Tag abschließen · Di, 22. Dez.")
        #expect(ThaliaRoute.closeWeek(week).title() == "Woche abschließen · KW 51")
        #expect(ThaliaRoute.capture("note").title() == "Erfassen")
        #expect(ThaliaRoute.settings(nil).title() == "Einstellungen")
        #expect(ThaliaRoute.legacy("work").title() == "Thalia")
    }

    @Test func onlyPlacesTravel() {
        let others: [ThaliaRoute] = [
            .closeDay(nil), .closeDay(day), .closeWeek(nil), .closeWeek(week), .capture("note"), .focus, .glance,
            .settings(nil), .settings("widgets"), .legacy("work"), .legacy("create"), .legacy("past-import:2026-W47"),
        ]
        for other in others {
            #expect(!other.isPlace, "\(other.urlString)")
        }
    }

    @Test func unknownInputGivesNil() {
        #expect(handoffRoute("https://example.com/category/1.2") == nil)
        #expect(handoffRoute("thalia://category/1.2/morgen") == nil)
        #expect(handoffRoute("thalia://category/1.2/2026-13-40") == nil)
        #expect(handoffRoute("thalia://category/1%2C2") == nil)
        #expect(handoffRoute("thalia://category/1.2%201") == nil)
        #expect(handoffRoute("thalia://category/" + String(repeating: "1", count: 33)) == nil)
        #expect(handoffRoute("thalia://day/2026-12-32") == nil)
        #expect(handoffRoute("thalia://week/2026-W54") == nil)
        #expect(handoffRoute("thalia://goal/1.2") == nil)
        #expect(handoffRoute("") == nil)
        #expect(handoffRoute("thalia") == nil)
    }
}
