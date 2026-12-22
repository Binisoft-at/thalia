import SwiftUI
import BinisoftKit
import ThaliaCore

/// v18 (WP30): Handoff between iPhone, iPad and Mac. The main window advertises the place it shows – Heute on a day or
/// at a category's page, a week, Ziele or a goal's page, Rückblick (`AppModel.handoffRoute`) – as a thalia:// link; the
/// other device opens that link the way it opens any link (`AppModel.route`; on the Mac the main window comes to the
/// front). Never the demo, the tour or its practice page; the watch takes no part.
enum ThaliaActivity {
    /// "<bundle ID>.view" – the same on iPhone, iPad and Mac (one bundle ID); both Info.plists list it under
    /// NSUserActivityTypes as `$(PRODUCT_BUNDLE_IDENTIFIER).view`.
    static var type: String {
        (Bundle.main.bundleIdentifier ?? AppInfo.urlScheme) + ".view"
    }

    /// The key of the link in `userInfo`.
    static let urlKey = "url"

    /// Fills the advertised activity: the place's title, its link (in `userInfo` and as the target content), for Handoff
    /// only – not for Spotlight.
    @MainActor
    static func fill(_ activity: NSUserActivity, route: ThaliaRoute, app: AppModel) {
        let link: String = route.urlString
        activity.title = ThaliaActivity.title(of: route, app: app)
        activity.addUserInfoEntries(from: [ThaliaActivity.urlKey: link])
        activity.targetContentIdentifier = link
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
    }

    /// „Heute“, „Di, 22. Dez.“, „KW 51“, „1.2 Training“ (the category's title from the store), „Ziel 3“, „Rückblick“.
    @MainActor
    static func title(of route: ThaliaRoute, app: AppModel) -> String {
        guard case .category(let key, _) = route else { return route.title() }
        let titles: [String: String] = app.store.categoryTitles()
        return route.title(categoryTitle: titles[key] ?? "")
    }

    /// The place a continued activity names – a place only (`ThaliaRoute.isPlace`), never a sheet; nil otherwise.
    static func place(of activity: NSUserActivity) -> ThaliaRoute? {
        let stored: String? = activity.userInfo?[ThaliaActivity.urlKey] as? String
        guard let text = stored ?? activity.targetContentIdentifier, let url = URL(string: text) else { return nil }
        guard let found = ThaliaRoute(url: url), found.isPlace else { return nil }
        return found
    }

    /// Opens the place another device handed over, as a link would (`AppModel.route`). Anything else is ignored.
    @MainActor
    static func continueActivity(_ activity: NSUserActivity, app: AppModel) {
        guard let found = ThaliaActivity.place(of: activity) else {
            AppLog.info("Handoff without a place", category: "app")
            return
        }
        AppLog.info("Handoff to \(found.destination)", category: "app")
        app.route(found.destination)
    }
}

/// v18 (WP30): the main window's Handoff (RootView) – it advertises the place while the window is in use (not in the
/// background) and opens a place handed over from another device. On the Mac the existing main window takes Handoff and
/// links instead of SwiftUI opening a second one (one main window, R30).
struct HandoffActivity: ViewModifier {
    let app: AppModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let route: ThaliaRoute? = app.handoffRoute
        let advertises: Bool = route != nil && scenePhase != .background
        let handled = content
            .userActivity(ThaliaActivity.type, isActive: advertises) { activity in
                guard let route else { return }
                ThaliaActivity.fill(activity, route: route, app: app)
            }
            .onContinueUserActivity(ThaliaActivity.type) { activity in
                ThaliaActivity.continueActivity(activity, app: app)
            }
        #if os(macOS)
        let events: Set<String> = ThaliaActivity.windowEvents
        return handled.handlesExternalEvents(preferring: events, allowing: events)
        #else
        return handled
        #endif
    }
}

#if os(macOS)
extension ThaliaActivity {
    /// Every external event (Handoff, a thalia:// link, a CSV from the Dock) goes to the main window that is open.
    static let windowEvents: Set<String> = ["*"]
}
#endif
