import Foundation
import Testing
@testable import ThaliaCore

/// v18 (WP20): links into Thalia – every form, old names and bad input.
@Suite("v18 deep links")
struct ThaliaRouteTests {
    func thaliaRoute(_ text: String) -> ThaliaRoute? {
        guard let url = URL(string: text) else { return nil }
        return ThaliaRoute(url: url)
    }

    @Test func todayAndDay() {
        #expect(thaliaRoute("thalia://today") == .today)
        #expect(thaliaRoute("thalia://day/2026-12-21") == .day(DayKey(year: 2026, month: 12, day: 21)))
        #expect(thaliaRoute("thalia://day") == .today)
        #expect(thaliaRoute("thalia://day/") == .today)
    }

    @Test func weekWithAndWithoutItsKey() {
        #expect(thaliaRoute("thalia://week/2026-W52") == .week(WeekKey(year: 2026, week: 52)))
        // Without a week: the old name, which shows this week.
        #expect(thaliaRoute("thalia://week") == .legacy("week"))
    }

    @Test func goal() {
        #expect(thaliaRoute("thalia://goal/3") == .goal("3"))
        #expect(thaliaRoute("thalia://goal/10") == .goal("10"))
        #expect(thaliaRoute("thalia://goal") == .legacy("goals"))
    }

    @Test func closing() {
        #expect(thaliaRoute("thalia://close-day") == .closeDay(nil))
        #expect(thaliaRoute("thalia://close-day/2026-12-21") == .closeDay(DayKey(year: 2026, month: 12, day: 21)))
        #expect(thaliaRoute("thalia://close-week") == .closeWeek(nil))
        #expect(thaliaRoute("thalia://close-week/2026-W52") == .closeWeek(WeekKey(year: 2026, week: 52)))
    }

    @Test func captureKinds() {
        for kind in ["expense", "note", "measure", "work"] {
            #expect(thaliaRoute("thalia://capture/\(kind)") == .capture(kind), "\(kind)")
        }
        #expect(thaliaRoute("thalia://capture/NOTE") == .capture("note"))
        // Without a kind: the "Erfassen" sheet.
        #expect(thaliaRoute("thalia://capture") == .legacy("create"))
    }

    @Test func focusGlanceAndSettings() {
        #expect(thaliaRoute("thalia://focus") == .focus)
        #expect(thaliaRoute("thalia://glance") == .glance)
        #expect(thaliaRoute("thalia://settings") == .settings(nil))
        #expect(thaliaRoute("thalia://settings/widgets") == .settings("widgets"))
    }

    @Test func oldNamesStayLegacy() {
        #expect(thaliaRoute("thalia://work") == .legacy("work"))
        #expect(thaliaRoute("thalia://expense") == .legacy("expense"))
        #expect(thaliaRoute("thalia://goals") == .legacy("goals"))
        #expect(thaliaRoute("thalia://connected-apps") == .legacy("connected-apps"))
        // An argument goes along as the old "name:argument".
        #expect(thaliaRoute("thalia://past-import/2026-W47") == .legacy("past-import:2026-W47"))
        // Without "//" the path is the name, as before.
        #expect(thaliaRoute("thalia:today") == .today)
        #expect(thaliaRoute("thalia:close-day:2026-11-16") == .legacy("close-day:2026-11-16"))
    }

    @Test func badInput() {
        #expect(thaliaRoute("https://example.com/day/2026-12-21") == nil)
        #expect(thaliaRoute("file:///tmp/plan.csv") == nil)
        #expect(thaliaRoute("thalia://day/morgen") == nil)
        #expect(thaliaRoute("thalia://day/2026-13-40") == nil)
        #expect(thaliaRoute("thalia://week/2026-W60") == nil)
        #expect(thaliaRoute("thalia://week/2026-12-21") == nil)
        #expect(thaliaRoute("thalia://close-day/gestern") == nil)
        #expect(thaliaRoute("thalia://close-week/KW") == nil)
        #expect(thaliaRoute("thalia://goal/1.2") == nil)
        #expect(thaliaRoute("thalia://capture/pizza") == nil)
        #expect(thaliaRoute("thalia://settings/a.b") == nil)
    }

    @Test func schemeAndNameIgnoreCase() {
        #expect(thaliaRoute("THALIA://Today") == .today)
        #expect(thaliaRoute("Thalia://GOAL/3") == .goal("3"))
    }

    @Test func destinationIsTheAppsRouteName() {
        let day = DayKey(year: 2026, month: 12, day: 21)
        let week = WeekKey(year: 2026, week: 52)
        #expect(ThaliaRoute.today.destination == "today")
        #expect(ThaliaRoute.day(day).destination == "day:2026-12-21")
        #expect(ThaliaRoute.week(week).destination == "week:2026-W52")
        #expect(ThaliaRoute.goal("3").destination == "goal:3")
        #expect(ThaliaRoute.closeDay(nil).destination == "close-day")
        #expect(ThaliaRoute.closeDay(day).destination == "close-day:2026-12-21")
        #expect(ThaliaRoute.closeWeek(nil).destination == "close-week")
        #expect(ThaliaRoute.closeWeek(week).destination == "close-week:2026-W52")
        #expect(ThaliaRoute.capture("note").destination == "capture:note")
        #expect(ThaliaRoute.focus.destination == "focus")
        #expect(ThaliaRoute.glance.destination == "glance")
        #expect(ThaliaRoute.settings(nil).destination == "settings")
        #expect(ThaliaRoute.settings("widgets").destination == "settings:widgets")
        #expect(ThaliaRoute.legacy("work").destination == "work")
    }

    @Test func linksGoRoundTrip() {
        let day = DayKey(year: 2026, month: 12, day: 21)
        let routes: [ThaliaRoute] = [
            .today, .day(day), .week(WeekKey(year: 2026, week: 52)), .goal("3"), .closeDay(nil), .closeDay(day),
            .closeWeek(nil), .capture("measure"), .focus, .glance, .settings(nil), .settings("widgets"),
            .legacy("work"), .legacy("past-import:2026-W47"),
        ]
        for route in routes {
            let back: ThaliaRoute? = route.url.flatMap { ThaliaRoute(url: $0) }
            #expect(back == route, "\(route.urlString)")
        }
        #expect(ThaliaRoute.day(day).urlString == "thalia://day/2026-12-21")
        #expect(ThaliaRoute.closeDay(nil).urlString == "thalia://close-day")
    }
}
