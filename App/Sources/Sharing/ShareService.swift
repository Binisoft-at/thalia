import Foundation
import SwiftData
import Observation
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 – "Teilen und Rechenschaft", the service the screens use (`app.sharing`):
//   - Owner side: the shares this person started (`OutgoingShare`, private `AppSetting` records `share.out.<id>`, synced to
//     the person's devices). A live share keeps its public records up to date (`publish`, the plan is Core's
//     `SharePublishPlan`): when the app goes to the background (at most every 10 minutes), after "Tag abschließen" and
//     "Woche abschließen", and with "Jetzt aktualisieren" (forced). "Teilen beenden" deletes every record it wrote.
//     Feedback of the other person (`fb-<week>`, current and last week) is fetched at app start / foreground (at most every
//     30 minutes), on the sharing page and in step 3 of the planning, and stored as `PlanSurveyAnswers` (`source: .shared`)
//     – unless answers given on this device exist: then it is offered ("Von <Name> erhalten – übernehmen?").
//   - Other side: someone else's invites this person accepted (`IncomingShare`, `share.in.<token>`). What is fetched is
//     kept on this device only (Application Support/Sharing/incoming.json, excluded from backups – never synced, never in
//     an export or a prompt); the feedback form writes `fb-<week>`.
//   - Never published: from the demo (`-Demo`), the tour's practice page, the watch (this file isn't in the watch target),
//     or for a share without consent – a share exists only after "Teilen starten" on the consent sheet (`startShare`).
//   - Device-local: when each share was last published, which week records this device wrote, the weeks the share's
//     `meta` listed when last fetched, when feedback was last fetched, which offers were dismissed (UserDefaults).
// Logs never carry a name, a token, a key or a payload – counts and CloudKit codes only.

// MARK: - The snapshot of a week

/// A week of this person's store as a share shows it – built from `WeekContext.reportInput()`, the input the week report
/// and the PDF are built from, and for a frozen closed week with the score and goal scores it stored (as
/// `WeekContext.shownScore` shows them).
@MainActor
enum ShareSnapshots {
    static func make(context: WeekContext, scope: ShareScope, ownerName: String, now: Date) -> SharedWeekSnapshot {
        // Never Apple Health: neither a Health-backed measure (Core: "nicht geteilt") nor the values another device shares.
        let input: WeekReportInput = context.reportInput(sharedHealth: false)
        let storedScore: Double? = context.keepsStoredScore ? context.shownScore : nil
        let storedGoalScores: [String: Double] = context.storedGoalScores ?? [:]
        return SharedWeekSnapshot.make(input: input, scope: scope, ownerName: ownerName, now: now, storedScore: storedScore,
                                       storedGoalScores: storedGoalScores)
    }
}

// MARK: - What the screens read

/// What this device fetched of one share it follows: the meta, the running week (`now`), the weeks before (newest first,
/// at most 8 with the running one), whether it ended, and the feedback this device sent. Device-local (`ShareCache`).
struct FollowedShare: Codable, Equatable, Sendable {
    var meta: ShareMeta?
    /// The running week (`now`).
    var current: SharedWeekSnapshot?
    /// The weeks before (`week-<key>`), newest first – without the running one.
    var weeks: [SharedWeekSnapshot]
    /// "Geteilt beendet": the meta is missing or says so.
    var ended: Bool
    /// Seconds since 1970 of the last successful fetch.
    var fetchedSeconds: Double?
    /// The feedback this device sent, one per week.
    var sent: [ShareFeedback]

    init() {
        meta = nil
        current = nil
        weeks = []
        ended = false
        fetchedSeconds = nil
        sent = []
    }

    enum CodingKeys: String, CodingKey { case meta, current, weeks, ended, fetchedSeconds, sent }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        meta = (try? c.decodeIfPresent(ShareMeta.self, forKey: .meta)) ?? nil
        current = (try? c.decodeIfPresent(SharedWeekSnapshot.self, forKey: .current)) ?? nil
        weeks = (try? c.decodeIfPresent([SharedWeekSnapshot].self, forKey: .weeks)) ?? []
        ended = (try? c.decodeIfPresent(Bool.self, forKey: .ended)) ?? false
        fetchedSeconds = (try? c.decodeIfPresent(Double.self, forKey: .fetchedSeconds)) ?? nil
        sent = (try? c.decodeIfPresent([ShareFeedback].self, forKey: .sent)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(meta, forKey: .meta)
        try c.encodeIfPresent(current, forKey: .current)
        try c.encode(weeks, forKey: .weeks)
        try c.encode(ended, forKey: .ended)
        try c.encodeIfPresent(fetchedSeconds, forKey: .fetchedSeconds)
        try c.encode(sent, forKey: .sent)
    }

    /// When it was last fetched.
    var fetchedAt: Date? {
        get { fetchedSeconds.map { Date(timeIntervalSince1970: $0) } }
        set { fetchedSeconds = newValue?.timeIntervalSince1970 }
    }

    /// Every week shown, newest first: the running one, then the weeks before – at most 8 (the week picker).
    var allWeeks: [SharedWeekSnapshot] {
        let others: [SharedWeekSnapshot] = weeks.filter { $0.week != current?.week }
        let all: [SharedWeekSnapshot] = (current.map { [$0] } ?? []) + others.sorted { $0.week > $1.week }
        return Array(all.prefix(SharePublishPlan.keptWeeks))
    }

    /// The week `week` (nil: the running one, else the newest there is).
    func snapshot(_ week: WeekKey? = nil) -> SharedWeekSnapshot? {
        guard let week else { return current ?? allWeeks.first }
        return allWeeks.first { $0.week == week }
    }

    /// The feedback this device sent for `week`.
    func sentFeedback(_ week: WeekKey) -> ShareFeedback? {
        sent.first { $0.week == week }
    }
}

/// Something that went wrong with a share – the title and hint of an error card with one action ("Erneut versuchen" when
/// `canRetry`). German, "du" form.
struct ShareProblem: Equatable, Sendable {
    var title: String
    var hint: String
    var canRetry: Bool

    init(title: String, hint: String, canRetry: Bool = true) {
        self.title = title
        self.hint = hint
        self.canRetry = canRetry
    }

    /// What was being done – an offline device is told what happens next on that path (nothing watches the connection).
    enum Action: Equatable, Sendable {
        /// The owner's device writing or deleting its records.
        case publish
        /// The other person sending feedback.
        case send
        /// Fetching (a followed week, the feedback received).
        case read
    }

    /// From a `ShareError` (Core: "Einladung ungültig", "Daten beschädigt", "Neuere Thalia-Version nötig", "Zu viele
    /// Daten zum Teilen") or a `ShareCloudError` (iCloud).
    init(_ error: Error, action: Action = .read) {
        if let share = error as? ShareError {
            title = share.message
            hint = share.hint
            canRetry = share == .damaged
        } else {
            let cloud: ShareCloudError = ShareCloudError.from(error)
            title = cloud.title
            hint = cloud.hint
            canRetry = cloud.canRetry
            if cloud == .offline {
                switch action {
                case .publish:
                    hint = "Thalia versucht es beim nächsten Schließen der App wieder – oder tipp auf „Erneut versuchen“."
                case .send:
                    title = "Nicht gesendet – keine Verbindung"
                    hint = "Tipp erneut auf „Senden“, sobald du online bist. Deine Antworten bleiben hier stehen."
                case .read:
                    hint = "Thalia versucht es beim nächsten Öffnen wieder – oder tipp auf „Erneut versuchen“."
                }
            } else if action == .send && cloud != .notSignedIn {
                title = "Nicht gesendet – " + cloud.title
            }
        }
    }

    /// The other side has no questionnaire to answer yet (no `meta` fetched).
    static let noQuestions = ShareProblem(title: "Noch keine Fragen da", hint: "Aktualisiere die geteilte Woche und versuch es erneut.")

    /// The other side before the owner's first upload landed: no meta yet, and this device never saw one – not "Geteilt
    /// beendet".
    static func waiting(_ name: String) -> ShareProblem {
        ShareProblem(title: "Noch nichts da",
                     hint: "Die Woche von \(name) ist noch nicht hochgeladen. \(name) muss Thalia einmal öffnen und bei iCloud angemeldet sein – versuch es gleich noch mal.")
    }
}

/// A share's state for its row and page: the last update on this device, a run in progress, the last problem.
struct ShareStatus: Equatable, Sendable {
    /// Owner side: the last publish from this device; other side: the last fetch.
    var lastUpdate: Date?
    var isWorking = false
    var problem: ShareProblem?

    init(lastUpdate: Date? = nil, isWorking: Bool = false, problem: ShareProblem? = nil) {
        self.lastUpdate = lastUpdate
        self.isWorking = isWorking
        self.problem = problem
    }

    /// "Zuletzt aktualisiert vor 5 Min.", "Zuletzt aktualisiert gestern, 21:14"; "Noch nicht aktualisiert".
    func updateText(now: Date = Date()) -> String {
        guard let lastUpdate else { return "Noch nicht aktualisiert" }
        return "Zuletzt aktualisiert " + SyncDevice.seenText(lastUpdate, now: now)
    }
}

/// Kv13: what became of an answer link (`ShareService.importAnswer`).
enum FeedbackLinkImport: Equatable {
    /// Stored as the week's answers.
    case stored(shareID: String, name: String, week: WeekKey)
    /// The week has other answers: „übernehmen?“ (the share's page and the planning step show the offer).
    case offered(shareID: String, name: String, week: WeekKey)
    /// The same answers are there already.
    case unchanged(shareID: String, name: String, week: WeekKey)
    /// No share of this person has the link's token (another person's link, or the share was removed).
    case unknownShare
    /// The share was ended – nothing is taken any more.
    case ended(name: String)
    /// A week in the future or longer ago than `FeedbackLink.acceptedWeeks`.
    case wrongWeek(name: String, week: WeekKey)
    /// The answers can't be opened (changed on the way, cut off).
    case damaged

    /// The share and week to show afterwards; nil when nothing was taken.
    var shown: (shareID: String, week: WeekKey)? {
        switch self {
        case .stored(let id, _, let week), .offered(let id, _, let week), .unchanged(let id, _, let week): (id, week)
        case .unknownShare, .ended, .wrongWeek, .damaged: nil
        }
    }

    /// The note after it.
    var message: String {
        switch self {
        case .stored(_, let name, let week): "Rückmeldung von \(name) zu \(week.label) übernommen"
        case .offered(_, let name, let week): "Rückmeldung von \(name) zu \(week.label) erhalten – du hattest schon etwas eingetragen"
        case .unchanged(_, let name, let week): "Die Rückmeldung von \(name) zu \(week.label) ist schon da"
        case .unknownShare: "Diese Rückmeldung gehört zu keiner Person, mit der du teilst."
        case .ended(let name): "Das Teilen mit \(name) ist beendet – Thalia übernimmt nichts mehr."
        case .wrongWeek(let name, let week): "Die Rückmeldung von \(name) ist für \(week.label) – Thalia übernimmt nur die laufende Woche und die \(FeedbackLink.acceptedWeeks) davor."
        case .damaged: "Rückmeldung unvollständig – bitte den Link noch einmal schicken lassen."
        }
    }

    /// The symbol of the note.
    var symbol: String { shown == nil ? "exclamationmark.bubble" : "tray.and.arrow.down" }
}

/// Feedback fetched for a week that already has answers of this person (or of someone else): "Von <Name> erhalten –
/// übernehmen?" – `ShareService.acceptOffer` stores it, `dismissOffer` forgets it on this device.
struct ShareFeedbackOffer: Identifiable, Equatable, Sendable {
    /// The `OutgoingShare.id` it came through.
    let shareID: String
    /// Who sent it (their name, or the share's label when they gave none).
    let fromName: String
    let feedback: ShareFeedback
    /// What accepting stores.
    let record: PlanSurveyAnswers

    var id: String { feedback.fingerprint }
    var week: WeekKey { feedback.week }
    /// "Von Sam erhalten – übernehmen?"
    var title: String { ShareTexts.feedbackOffer(fromName) }
}

/// A publish run asked for while one of the same share was going – it runs once more afterwards.
struct ShareRerun: Equatable {
    /// "Woche abschließen" asked for this closed week too.
    var closedWeek: WeekKey?
}

/// What an invite is to this person ("Einladung annehmen").
enum ShareInviteCheck: Equatable {
    /// Not followed yet.
    case new
    /// Followed already (accepting again updates the name).
    case following(IncomingShare)
    /// One of this person's own shares.
    case own
}

// MARK: - Device-local state

/// What this device remembers about the sharing (never synced, never in a backup): UserDefaults for the real store,
/// memory for the demo and the practice page.
@MainActor
final class ShareDeviceState {
    private let defaults: UserDefaults?
    private var memory: [String: Any] = [:]

    enum Keys {
        /// [share id: seconds since 1970] – the last publish run (also an ended share's clean-up).
        static let lastPublished = "sharing.device.lastPublished"
        /// [share id: ["2026-W52", …]] – the week records this device wrote.
        static let published = "sharing.device.published"
        /// [share id: ["2026-W52", …]] – the weeks of the share's `meta` when last fetched or written.
        static let listed = "sharing.device.listed"
        /// Seconds since 1970 – the last feedback fetch.
        static let lastFeedbackFetch = "sharing.device.lastFeedbackFetch"
        /// [fingerprint] – offers dismissed on this device.
        static let dismissedOffers = "sharing.device.dismissedOffers"
        /// [share id: seconds since 1970] – the share's `modifiedAt` when this device last wrote every kept week with its
        /// scope (`SharePublishPlan.make(rescope:)` when it differs).
        static let scopeStamps = "sharing.device.scopeStamps"
        /// [record name] – `fb-<week>` records of a followed share that was removed whose deletion failed (retried at the
        /// next start and refresh).
        static let pendingFeedbackDeletes = "sharing.device.pendingFeedbackDeletes"
    }

    /// Failed feedback deletions remembered at most.
    static let pendingLimit = 1_000

    /// Offers remembered as dismissed at most.
    static let dismissedLimit = 200

    /// nil: memory only.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
    }

    private func read(_ key: String) -> Any? {
        if let defaults { return defaults.object(forKey: key) }
        return memory[key]
    }

    private func write(_ key: String, _ value: Any?) {
        if let defaults {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        } else {
            memory[key] = value
        }
    }

    private func seconds(_ key: String) -> [String: Double] { read(key) as? [String: Double] ?? [:] }

    private func lists(_ key: String) -> [String: [String]] { read(key) as? [String: [String]] ?? [:] }

    func lastPublished(_ id: String) -> Date? {
        seconds(Keys.lastPublished)[id].map { Date(timeIntervalSince1970: $0) }
    }

    func setLastPublished(_ date: Date?, for id: String) {
        var all: [String: Double] = seconds(Keys.lastPublished)
        all[id] = date?.timeIntervalSince1970
        write(Keys.lastPublished, all)
    }

    func published(_ id: String) -> [WeekKey] {
        (lists(Keys.published)[id] ?? []).compactMap { WeekKey($0) }
    }

    func setPublished(_ weeks: [WeekKey], for id: String) {
        var all: [String: [String]] = lists(Keys.published)
        all[id] = weeks.isEmpty ? nil : weeks.map(\.string)
        write(Keys.published, all)
    }

    func listed(_ id: String) -> [WeekKey] {
        (lists(Keys.listed)[id] ?? []).compactMap { WeekKey($0) }
    }

    func setListed(_ weeks: [WeekKey], for id: String) {
        var all: [String: [String]] = lists(Keys.listed)
        all[id] = weeks.isEmpty ? nil : weeks.map(\.string)
        write(Keys.listed, all)
    }

    /// Whether this device wrote every kept week of `share` with its current scope (its `modifiedAt` then).
    func wroteAllWeeks(of share: OutgoingShare) -> Bool {
        guard let stamp = seconds(Keys.scopeStamps)[share.id] else { return false }
        return abs(stamp - share.modifiedAt.timeIntervalSince1970) < 0.5
    }

    func setScopeStamp(_ date: Date?, for id: String) {
        var all: [String: Double] = seconds(Keys.scopeStamps)
        all[id] = date?.timeIntervalSince1970
        write(Keys.scopeStamps, all)
    }

    var pendingFeedbackDeletes: [String] {
        get { read(Keys.pendingFeedbackDeletes) as? [String] ?? [] }
        set {
            let kept: [String] = Array(newValue.suffix(ShareDeviceState.pendingLimit))
            write(Keys.pendingFeedbackDeletes, kept.isEmpty ? nil : kept)
        }
    }

    var lastFeedbackFetch: Date? {
        get { (read(Keys.lastFeedbackFetch) as? Double).map { Date(timeIntervalSince1970: $0) } }
        set { write(Keys.lastFeedbackFetch, newValue?.timeIntervalSince1970) }
    }

    func isDismissed(_ fingerprint: String) -> Bool {
        (read(Keys.dismissedOffers) as? [String] ?? []).contains(fingerprint)
    }

    func dismiss(_ fingerprint: String) {
        var all: [String] = read(Keys.dismissedOffers) as? [String] ?? []
        guard !all.contains(fingerprint) else { return }
        all.append(fingerprint)
        write(Keys.dismissedOffers, Array(all.suffix(ShareDeviceState.dismissedLimit)))
    }
}

/// What this device fetched of the shares it follows (`FollowedShare` by token): one JSON file in
/// Application Support/Sharing/, excluded from backups – never synced, never in an export or a prompt. Memory only for the
/// demo and the practice page.
@MainActor
final class ShareCache {
    private let url: URL?

    init(onDisk: Bool) {
        url = onDisk ? ShareCache.fileURL() : nil
    }

    static func fileURL() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent("Sharing", isDirectory: true).appendingPathComponent("incoming.json")
    }

    func read() -> [String: FollowedShare] {
        guard let url, let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: FollowedShare].self, from: data)) ?? [:]
    }

    func write(_ entries: [String: FollowedShare]) {
        guard let url else { return }
        let manager = FileManager.default
        if entries.isEmpty {
            try? manager.removeItem(at: url)
            return
        }
        var folder: URL = url.deletingLastPathComponent()
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            let data: Data = try SharePayloadJSON.encode(entries)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: [.atomic])
            #endif
        } catch {
            AppLog.warning("Sharing: the device cache couldn't be written (\(error.localizedDescription))", category: "sharing")
        }
    }
}

// MARK: - The service

/// "Teilen und Rechenschaft" for the screens – `AppModel.sharing`. See the file's note for what runs when.
///
///     // Consent sheet, "Teilen starten":
///     let share = app.sharing.startShare(partnerLabel: "Sam", ownerName: app.sharing.defaultOwnerName(),
///                                        scope: scope, mode: .live)
///     share.invite?.link                       // the link for the QR code and the share sheet
///     await app.sharing.publish(share, forced: true)   // "Jetzt aktualisieren"
///     // Following:
///     app.sharing.addInvite(invite, myName: "Kim")
///     await app.sharing.refresh(share, force: true)    // pull to refresh
///     app.sharing.followedShare(share)?.allWeeks       // the week picker
@MainActor
@Observable
final class ShareService {
    /// Where the service runs.
    enum Kind: Equatable, Sendable {
        /// The real store: CloudKit's public database.
        case live
        /// `-Demo` (CI screenshots): `DemoShareCloud` with canned shares, nothing online, nothing published.
        case demo
        /// The tour's practice page: like the demo.
        case practice
    }

    let kind: Kind
    /// Payloads in and out of `CD_value` (AES-GCM, SHA-256 names).
    let codec: ShareCodec
    private let container: ModelContainer
    private let cloud: (any ShareCloud)?
    private let device: ShareDeviceState
    private let cache: ShareCache
    /// Status keys with a run in progress (one at a time per share).
    @ObservationIgnored private var inFlight: Set<String> = []
    /// Publish runs asked for while one of that share was going (by share id): once more when it ends, with the newest
    /// stored share – a „Teilen beenden“ meanwhile is never dropped.
    @ObservationIgnored private var reruns: [String: ShareRerun] = [:]
    /// Ended shares whose clean-up was started in this launch (the sync brought the end, or „Teilen beenden“ here).
    @ObservationIgnored private var cleanUpsStarted: Set<String> = []
    @ObservationIgnored private var isFetchingFeedback = false
    /// Every share this person started, also those in the trash (their clean-up still runs).
    @ObservationIgnored private var allOutgoing: [OutgoingShare] = []

    /// The shares this person started, not deleted: active ones first, newest first (ended ones stay until removed).
    private(set) var outgoing: [OutgoingShare] = []
    /// The shares this person follows (active), newest first.
    private(set) var incoming: [IncomingShare] = []
    /// What this device fetched of them, by token (`IncomingShare.id`).
    private(set) var followed: [String: FollowedShare] = [:]
    /// Feedback fetched per share (`OutgoingShare.id`), checked against this person's questionnaire, newest week first.
    private(set) var received: [String: [ShareFeedback]] = [:]
    /// Fetched feedback waiting for "übernehmen?" (the week has other answers).
    private(set) var offers: [ShareFeedbackOffer] = []
    /// Kv14: the CloudKit web token for „Antworten automatisch empfangen“ (`share.web.token`, synced with the private data,
    /// never in a backup or a prompt); nil while it is off.
    private(set) var webToken: String?
    /// By `statusKey`.
    private(set) var statuses: [String: ShareStatus] = [:]
    /// The demo's followed share (Alex) – the launch screens open it.
    private(set) var demoIncomingID: String?

    /// - Parameters:
    ///   - mode: the store's mode – CloudKit only for a store that syncs (`containerID`); nil: nothing can be shared.
    ///   - kind: `.demo` / `.practice` use `DemoShareCloud`, memory-only state and canned shares.
    init(container: ModelContainer, mode: StorageMode, kind: Kind, defaults: UserDefaults = .standard) {
        self.kind = kind
        self.container = container
        codec = ShareCodec(cipher: CryptoKitShareCipher())
        switch kind {
        case .live:
            if let containerID = mode.containerID {
                cloud = CloudKitShareCloud(containerID: containerID)
            } else {
                cloud = nil
            }
            device = ShareDeviceState(defaults: defaults)
            cache = ShareCache(onDisk: true)
        case .demo, .practice:
            cloud = DemoShareCloud()
            device = ShareDeviceState(defaults: nil)
            cache = ShareCache(onDisk: false)
        }
        followed = cache.read()
        if kind == .live {
            reload()
            retryFeedbackDeletesSoon()
        } else {
            prepareDemo()
        }
    }

    private var store: TrackerStore { TrackerStore(context: container.mainContext) }

    // MARK: State

    /// The demo or the practice page: nothing is published, nothing goes online.
    var isDemo: Bool { kind != .live }

    /// This person's own records may be written here: the real store with iCloud – never the demo, the practice page or
    /// the watch.
    var canPublish: Bool { kind == .live && ShareService.platformPublishes && cloud != nil }

    /// iCloud is there (or the demo's cloud): shares can be followed, feedback sent. False in a build without iCloud.
    var isAvailable: Bool { cloud != nil }

    /// Never on the watch.
    static var platformPublishes: Bool {
        #if os(watchOS)
        return false
        #else
        return true
        #endif
    }

    /// The shares that are not ended.
    var activeOutgoing: [OutgoingShare] { outgoing.filter(\.isActive) }
    /// The live shares whose records are kept up to date.
    var liveShares: [OutgoingShare] { outgoing.filter(\.publishes) }
    /// The active "Wochenbericht per Nachricht" shares ("Wochenbericht senden" at the week close).
    var reportShares: [OutgoingShare] { outgoing.filter { $0.isActive && $0.mode == .report } }
    /// Following anyone ("Geteilt mit mir" in the Mac sidebar and Today's ⋯).
    var followsAnyone: Bool { !incoming.isEmpty }

    /// The status key of a share ("out.<id>", "in.<token>").
    static func statusKey(_ share: OutgoingShare) -> String { "out." + share.id }
    static func statusKey(_ share: IncomingShare) -> String { "in." + share.id }

    /// The state of one of this person's shares.
    func status(of share: OutgoingShare) -> ShareStatus {
        statuses[ShareService.statusKey(share)] ?? ShareStatus(lastUpdate: device.lastPublished(share.id))
    }

    /// The state of a share this person follows.
    func status(of share: IncomingShare) -> ShareStatus {
        statuses[ShareService.statusKey(share)] ?? ShareStatus(lastUpdate: followed[share.id]?.fetchedAt)
    }

    /// Reads the share records again (after a sync, after changes on this device).
    func reload() {
        let store = self.store
        let all: [OutgoingShare] = store.records(OutgoingShare.self, includeDeleted: true)
        allOutgoing = all
        let shown: [OutgoingShare] = all.filter { $0.deletedAt == nil }.sorted { (a: OutgoingShare, b: OutgoingShare) -> Bool in
            if a.isActive != b.isActive { return a.isActive }
            return a.createdAt > b.createdAt
        }
        if shown != outgoing { outgoing = shown }
        let token: String? = store.setting(SettingKeys.shareWebToken).flatMap { FeedbackLink.CloudDelivery.isToken($0) ? $0 : nil }
        if token != webToken { webToken = token }
        let allIncoming: [IncomingShare] = store.records(IncomingShare.self)
        let following: [IncomingShare] = allIncoming.filter(\.isActive).sorted { $0.addedAt > $1.addedAt }
        if following != incoming { incoming = following }
        // An ended share this device wrote records for (another device ended it, the sync brought it): its clean-up starts
        // now – once per launch; a failed one runs again at the next publishing.
        if canPublish {
            for share in all where !share.isActive && !cleanUpsStarted.contains(share.id) && needsCleanUp(share) {
                cleanUpsStarted.insert(share.id)
                publishSoon(share, forced: true)
            }
        }
        // What this device fetched of a share removed (here or on another device) goes – and the feedback this person can
        // have sent through it is deleted (only for a share removed, not one that is just missing here).
        let tokens = Set(following.map(\.id))
        let stale: [String] = followed.keys.filter { !tokens.contains($0) }
        if !stale.isEmpty {
            let staleSet = Set(stale)
            let removed: [IncomingShare] = allIncoming.filter { (share: IncomingShare) -> Bool in
                staleSet.contains(share.id) && share.removedAt != nil
            }
            for share in removed {
                let sent: [WeekKey] = followed[share.id]?.sent.map(\.week) ?? []
                deleteSentFeedbackSoon(share, sent: sent)
            }
            for token in stale { followed[token] = nil }
            cache.write(followed)
        }
    }

    /// An ended live share this device still has to clean up: it wrote week records, or it last published before the end.
    private func needsCleanUp(_ share: OutgoingShare) -> Bool {
        guard !share.isActive, share.modeText != OutgoingShare.Mode.report.rawValue else { return false }
        if !device.published(share.id).isEmpty { return true }
        guard let last = device.lastPublished(share.id) else { return false }
        let end: Date = [share.endedAt, share.deletedAt].compactMap { $0 }.min() ?? Date()
        return last < end
    }

    /// „Teilen beenden“ isn't done yet on this device: the clean-up failed (the status says why) or hasn't run – until
    /// then the other person still sees the last state. False for an active share and a week report.
    func cleanUpPending(_ share: OutgoingShare) -> Bool {
        guard !share.isActive, share.modeText != OutgoingShare.Mode.report.rawValue else { return false }
        if statuses[ShareService.statusKey(share)]?.problem != nil { return true }
        return needsCleanUp(share)
    }

    /// This person's name for a new invite: the tracking profile's (`TrackingRules.name`), else empty.
    func defaultOwnerName() -> String {
        ShareInvite.cleanName(store.trackingRules.name ?? "")
    }

    /// The annual goals (the scope's goal selection, `ShareScope.goalKeys` = `GoalRecord.key`).
    func goals() -> [GoalRecord] {
        store.planningGoalRecords()
    }

    /// What `scope` shares, one line each (the share's row).
    func summaryLines(_ scope: ShareScope) -> [String] {
        scope.summaryLines(goals: goals())
    }

    /// What the other person sees and what stays with this person (the consent sheet, a share's page).
    func consentLines(_ scope: ShareScope, live: Bool) -> ShareScopeLines {
        scope.consentLines(goals: goals(), live: live)
    }

    // MARK: Owner side – starting, changing, ending

    /// "Teilen starten" on the consent sheet – the only way a share comes into being (consent). A live share publishes
    /// right away; its link is `invite?.link`.
    @discardableResult
    func startShare(partnerLabel: String, ownerName: String, scope: ShareScope, mode: OutgoingShare.Mode, now: Date = Date()) -> OutgoingShare {
        let share: OutgoingShare = OutgoingShare.make(partnerLabel: partnerLabel, ownerName: ownerName, scope: scope, mode: mode, now: now)
        let store = self.store
        store.withoutUndo { _ = store.save(share) }
        AppLog.info("Sharing: a share started (\(share.modeText))", category: "sharing")
        reload()
        let saved: OutgoingShare = outgoing.first { $0.id == share.id } ?? share
        if saved.publishes { publishSoon(saved, forced: true) }
        return saved
    }

    /// Saves a changed share (the scope, the label, the name in the invite) and republishes it.
    func update(_ share: OutgoingShare) {
        guard share.isActive else { return }
        let store = self.store
        store.withoutUndo { _ = store.save(share) }
        reload()
        if let saved = outgoing.first(where: { $0.id == share.id }), saved.publishes { publishSoon(saved, forced: true) }
    }

    /// "Teilen beenden": the share ends (`endedAt`) and every record it wrote is deleted – now, or at the next run when
    /// iCloud can't be reached (the status says so).
    func endShare(_ share: OutgoingShare, now: Date = Date()) async {
        let ended: OutgoingShare = share.ended(now: now)
        let store = self.store
        store.withoutUndo { _ = store.save(ended) }
        AppLog.info("Sharing: a share ended", category: "sharing")
        // The clean-up runs right here (not a second time from `reload`).
        cleanUpsStarted.insert(share.id)
        reload()
        let saved: OutgoingShare = allOutgoing.first { $0.id == share.id } ?? ended
        await publish(saved, forced: true, now: now)
    }

    /// An ended share leaves the list (its clean-up still runs at the next publish if it couldn't yet).
    func removeEnded(_ share: OutgoingShare, now: Date = Date()) {
        guard !share.isActive else { return }
        var copy: OutgoingShare = share
        copy.deletedAt = now
        let store = self.store
        store.withoutUndo { _ = store.save(copy) }
        statuses[ShareService.statusKey(share)] = nil
        reload()
    }

    // MARK: Owner side – publishing

    /// Publishes one share in a task of its own.
    func publishSoon(_ share: OutgoingShare, forced: Bool, closedWeek: WeekKey? = nil) {
        guard canPublish else { return }
        Task { @MainActor [weak self] in
            await self?.publish(share, forced: forced, closedWeek: closedWeek)
        }
    }

    /// Every share in a task of its own – after "Tag abschließen" (`forced`), after "Woche abschließen" (`closedWeek`).
    func publishAllSoon(forced: Bool, closedWeek: WeekKey? = nil) {
        guard canPublish, !allOutgoing.isEmpty else { return }
        Task { @MainActor [weak self] in
            await self?.publishAll(forced: forced, closedWeek: closedWeek)
        }
    }

    /// The app goes to the background: every share, at most every 10 minutes, with a little background time on the iPhone.
    func publishWhenLeaving() {
        guard canPublish, !allOutgoing.isEmpty else { return }
        BackgroundGrace.run("Thalia Teilen") { [weak self] in
            await self?.publishAll(forced: false)
        }
    }

    /// Every share this person started (also ended ones still to clean up) by its plan.
    func publishAll(forced: Bool, closedWeek: WeekKey? = nil) async {
        guard canPublish else { return }
        reload()
        for share in allOutgoing {
            await publish(share, forced: forced, closedWeek: closedWeek)
        }
    }

    /// One share by its plan (`SharePublishPlan`): the running week (`now`, `week-<key>`), at "Woche abschließen" the
    /// closed week, then `meta`; week records beyond 8 deleted; an ended share deletes everything once. `forced`: "Jetzt
    /// aktualisieren", closing a day or a week – no 10-minute wait. Never in the demo, the practice page or on the watch.
    /// The plan is made from the share as stored now (not the copy handed in). While a run of the same share is going, the
    /// call waits for it and then runs once more with the newest stored share – so „Teilen beenden“ always gets its
    /// clean-up, even right after „Jetzt aktualisieren“.
    func publish(_ share: OutgoingShare, forced: Bool, closedWeek: WeekKey? = nil, now: Date = Date()) async {
        guard canPublish, cloud != nil else { return }
        let key: String = ShareService.statusKey(share)
        guard !inFlight.contains(key) else {
            var rerun: ShareRerun = reruns[share.id] ?? ShareRerun()
            if let closedWeek { rerun.closedWeek = closedWeek }
            reruns[share.id] = rerun
            return
        }
        inFlight.insert(key)
        await run(share, forced: forced, closedWeek: closedWeek, now: now)
        inFlight.remove(key)
        guard let rerun = reruns.removeValue(forKey: share.id) else { return }
        reload()
        guard let latest = allOutgoing.first(where: { (stored: OutgoingShare) -> Bool in stored.id == share.id }) else { return }
        // An ended share by its plan (its clean-up once – after the run above if it didn't clean up yet), an active one forced.
        await publish(latest, forced: latest.isActive, closedWeek: rerun.closedWeek, now: Date())
    }

    /// One publish run of the stored `handed` share.
    private func run(_ handed: OutgoingShare, forced: Bool, closedWeek: WeekKey?, now: Date) async {
        guard let cloud else { return }
        reload()
        let share: OutgoingShare = allOutgoing.first { (stored: OutgoingShare) -> Bool in stored.id == handed.id } ?? handed
        let key: String = ShareService.statusKey(share)
        let today: DayKey = DayKey.today()
        let published: [WeekKey] = device.published(share.id)
        var listed: [WeekKey] = device.listed(share.id)
        // Changed since this device last wrote all its weeks (or never did): every kept week again with the new scope.
        let rescope: Bool = share.publishes && !device.wroteAllWeeks(of: share)
        var plan: SharePublishPlan = SharePublishPlan.make(
            share: share, currentWeek: today.week, closedWeek: closedWeek, published: published, listed: listed, now: now,
            lastPublished: device.lastPublished(share.id), forced: forced, rescope: rescope)
        guard plan.publish else { return }
        updateStatus(key) { (status: inout ShareStatus) in status.isWorking = true }
        do {
            if share.isActive {
                // The meta as it is online first: its weeks (another device of this person may have written some) – and a
                // meta gone although this person's devices wrote one means the share was ended on another device (only
                // ending deletes it): nothing is written then, the sync brings the end.
                let metaName: String = codec.recordName(token: share.token, slot: .meta)
                let online: [String: ShareCloudValue] = try await cloud.fetch([metaName])
                if let text = online[metaName]?.text {
                    if let meta = try? codec.payload(ShareMeta.self, from: text, key: share.key) {
                        listed = meta.weeks
                        device.setListed(listed, for: share.id)
                        plan = SharePublishPlan.make(
                            share: share, currentWeek: today.week, closedWeek: closedWeek, published: published, listed: listed, now: now,
                            lastPublished: device.lastPublished(share.id), forced: forced, rescope: rescope)
                    }
                } else if !published.isEmpty || !listed.isEmpty {
                    updateStatus(key) { (status: inout ShareStatus) in status.isWorking = false }
                    AppLog.notice("Sharing: the meta is gone – the share was ended on another device, nothing written", category: "sharing")
                    return
                }
            }
            let values: [String: String] = try self.values(for: plan, share: share, today: today, now: now)
            if !values.isEmpty { try await cloud.save(values) }
            let deletes: [String] = plan.deletes.map { codec.recordName(token: share.token, slot: $0) }
            if !deletes.isEmpty { try await cloud.delete(deletes) }
            device.setPublished(plan.weeks, for: share.id)
            device.setListed(plan.weeks, for: share.id)
            device.setLastPublished(now, for: share.id)
            device.setScopeStamp(share.isActive && !values.isEmpty ? share.modifiedAt : nil, for: share.id)
            updateStatus(key) { (status: inout ShareStatus) in
                status.isWorking = false
                status.problem = nil
                status.lastUpdate = now
            }
            AppLog.info("Sharing: published \(values.count) record(s), deleted \(deletes.count)", category: "sharing")
        } catch {
            let problem = ShareProblem(error, action: .publish)
            updateStatus(key) { (status: inout ShareStatus) in
                status.isWorking = false
                status.problem = problem
            }
            AppLog.warning("Sharing: publishing failed (\(problem.title))", category: "sharing")
        }
    }

    /// The sealed values of the plan's writes.
    private func values(for plan: SharePublishPlan, share: OutgoingShare, today: DayKey, now: Date) throws -> [String: String] {
        guard !plan.writes.isEmpty else { return [:] }
        let store = self.store
        var made: [WeekKey: SharedWeekSnapshot] = [:]
        func weekSnapshot(_ week: WeekKey) -> SharedWeekSnapshot {
            if let done = made[week] { return done }
            let context: WeekContext = store.weekContext(for: week, today: today, goalYear: false)
            let built: SharedWeekSnapshot = ShareSnapshots.make(context: context, scope: share.scope, ownerName: share.ownerName, now: now)
            made[week] = built
            return built
        }
        var values: [String: String] = [:]
        for slot in plan.writes {
            let name: String = codec.recordName(token: share.token, slot: slot)
            switch slot {
            case .now:
                values[name] = try codec.value(weekSnapshot(today.week), key: share.key)
            case .week(let week):
                values[name] = try codec.value(weekSnapshot(week), key: share.key)
            case .meta:
                let meta: ShareMeta = ShareMeta.make(share: share, survey: store.planSurvey(PlanSurvey.feedbackID),
                                                     goals: store.planningGoalRecords(), weeks: plan.weeks, now: now)
                values[name] = try codec.value(meta, key: share.key)
            case .feedback:
                continue
            }
        }
        return values
    }

    /// A week of `share` as the other person sees it (the share detail's preview, "Wochenbericht senden").
    func snapshot(for share: OutgoingShare, week: WeekKey, now: Date = Date()) -> SharedWeekSnapshot {
        let context: WeekContext = store.weekContext(for: week, today: DayKey.today(), goalYear: false)
        return ShareSnapshots.make(context: context, scope: share.scope, ownerName: share.ownerName, now: now)
    }

    /// "Wochenbericht senden": the text of only the shared scope (`ShareReportText.text`). A PDF of it may only be drawn
    /// from `ShareReportText.sections(_:)` – never `PDFExport`'s week PDF.
    func reportText(for share: OutgoingShare, week: WeekKey) -> String {
        ShareReportText.text(snapshot(for: share, week: week))
    }

    // MARK: Owner side – feedback

    /// Fetches the other person's feedback (current and last week) of every live share – at most every 30 minutes unless
    /// `force` (the sharing page, step 3 of the planning). New answers are stored (`PlanSurveyAnswers`, `source:
    /// .shared`); a week with other answers gets an offer instead. Errors show only when `force`.
    func fetchFeedback(force: Bool = false, now: Date = Date()) async {
        guard let cloud, !isFetchingFeedback else { return }
        // Kv14: with „Antworten automatisch empfangen“ on, the link shares too – the questionnaire page saves their answers
        // as `fb-<week>` (four weeks back: an answer can come late).
        let shares: [OutgoingShare] = outgoing.filter(\.publishes) + automaticLinkShares
        guard !shares.isEmpty else { return }
        guard force || SharePublishPlan.isDue(last: device.lastFeedbackFetch, now: now, interval: SharePublishPlan.feedbackInterval) else {
            return
        }
        isFetchingFeedback = true
        defer { isFetchingFeedback = false }
        device.lastFeedbackFetch = now
        let store = self.store
        let today: DayKey = DayKey.today()
        let survey: PlanSurvey = store.planSurvey(PlanSurvey.feedbackID)
        var pending: [ShareFeedbackOffer] = offers
        var stored = 0
        for share in shares {
            let key: String = ShareService.statusKey(share)
            let slots: [ShareSlot] = share.publishes
                ? SharePublishPlan.feedbackSlots(currentWeek: today.week)
                : FeedbackLink.cloudWeeks(currentWeek: today.week).map { ShareSlot.feedback($0) }
            let metaName: String = codec.recordName(token: share.token, slot: .meta)
            var names: [ShareSlot: String] = [:]
            for slot in slots { names[slot] = codec.recordName(token: share.token, slot: slot) }
            do {
                let fetched: [String: ShareCloudValue] = try await cloud.fetch(Array(names.values) + [metaName])
                // The weeks the share's meta lists (another device of this person may have written some).
                if let text = fetched[metaName]?.text, let meta = try? codec.payload(ShareMeta.self, from: text, key: share.key) {
                    device.setListed(meta.weeks, for: share.id)
                }
                var got: [ShareFeedback] = received[share.id] ?? []
                var slotProblem: ShareProblem? = nil
                for slot in slots {
                    guard let week = slot.week, let name = names[slot], let text = fetched[name]?.text else { continue }
                    var feedback: ShareFeedback
                    do {
                        feedback = try codec.payload(ShareFeedback.self, from: text, key: share.key)
                    } catch {
                        // One unreadable week doesn't hide the other (a newer Thalia, a record written with another key).
                        let problem = ShareProblem(error)
                        slotProblem = problem
                        AppLog.notice("Sharing: a feedback couldn't be opened (\(problem.title))", category: "sharing")
                        continue
                    }
                    // Signed with this person's own label of the share it came through, never the name its sender chose
                    // (someone else invited could sign as "Sam" and replace Sam's answers).
                    feedback = feedback.signed(as: share.partnerLabel)
                    guard let checked = feedback.validated(survey: survey, slotWeek: week) else { continue }
                    got.removeAll { $0.week == week }
                    got.append(checked)
                    let existing: PlanSurveyAnswers? = store.record(
                        PlanSurveyAnswers.self, key: PlanSurveyAnswers.key(week: week, surveyID: PlanSurvey.feedbackID))
                    switch checked.merge(into: existing, survey: survey, slotWeek: week, now: now) {
                    case .store(let record):
                        store.withoutUndo { _ = store.save(record) }
                        stored += 1
                        pending.removeAll { $0.shareID == share.id && $0.week == week }
                    case .offer(let record):
                        pending.removeAll { $0.shareID == share.id && $0.week == week }
                        if !device.isDismissed(checked.fingerprint) {
                            pending.append(ShareFeedbackOffer(shareID: share.id, fromName: checked.fromName, feedback: checked, record: record))
                        }
                    case .unchanged:
                        break
                    }
                }
                let sorted: [ShareFeedback] = got.sorted { $0.week > $1.week }
                if received[share.id] != sorted { received[share.id] = sorted }
                if force, let shown = slotProblem {
                    updateStatus(key) { (status: inout ShareStatus) in status.problem = shown }
                }
            } catch {
                let problem = ShareProblem(error)
                if force { updateStatus(key) { (status: inout ShareStatus) in status.problem = problem } }
                AppLog.notice("Sharing: fetching feedback failed (\(problem.title))", category: "sharing")
            }
        }
        if pending != offers { offers = pending }
        if stored > 0 { AppLog.info("Sharing: \(stored) feedback(s) stored", category: "sharing") }
    }

    /// `fetchFeedback` in a task of its own (app start, foreground).
    func fetchFeedbackSoon(force: Bool = false) {
        guard cloud != nil, !liveShares.isEmpty || !automaticLinkShares.isEmpty else { return }
        Task { @MainActor [weak self] in
            await self?.fetchFeedback(force: force)
        }
    }

    /// The feedback of `share`'s person, newest week first: what was fetched or came per link in this launch, and the
    /// answers stored from them (they sync – every device lists them, also after a restart).
    func receivedFeedback(_ share: OutgoingShare) -> [ShareFeedback] {
        var byWeek: [WeekKey: ShareFeedback] = [:]
        for feedback in storedFeedback(from: share.partnerLabel) { byWeek[feedback.week] = feedback }
        for feedback in received[share.id] ?? [] { byWeek[feedback.week] = feedback }
        return byWeek.values.sorted { $0.week > $1.week }
    }

    /// The stored answers that came from `label`'s person (signed with the share's label, `source: .shared`).
    private func storedFeedback(from label: String) -> [ShareFeedback] {
        let name: String = ShareInvite.cleanName(label)
        guard !name.isEmpty else { return [] }
        let records: [PlanSurveyAnswers] = store.records(PlanSurveyAnswers.self)
        return records.filter { (record: PlanSurveyAnswers) -> Bool in
            record.surveyID == PlanSurvey.feedbackID && record.source == .shared && record.hasAnswers
                && ShareFeedback.samePerson(record.respondent, name)
        }
        .map { (record: PlanSurveyAnswers) -> ShareFeedback in ShareFeedback(record, sentAt: record.createdAt) }
    }

    /// `share`'s person answered for `week` (stored, fetched, or waiting for „übernehmen?“).
    func hasAnswered(_ share: OutgoingShare, week: WeekKey) -> Bool {
        receivedFeedback(share).contains { $0.week == week }
            || offers.contains { $0.shareID == share.id && $0.week == week }
    }

    // MARK: Owner side – feedback per link (Kv13)

    /// The shares a questionnaire link can go out for: every active one this build understands – live, week report or
    /// only „Rückmeldung per Link“ (each has its token and key).
    var feedbackLinkShares: [OutgoingShare] {
        outgoing.filter { (share: OutgoingShare) -> Bool in
            share.isActive && share.isReadable && ShareInvite.isToken(share.token) && ShareInvite.isKey(share.key)
        }
    }

    /// The link to the questionnaire page for `share`'s person and `week`, with this person's „Rückmeldung“ questions.
    /// Kv14: with the web token set, the page also saves the answers itself (`cloudDelivery`).
    func feedbackLink(for share: OutgoingShare, week: WeekKey) -> String {
        FeedbackLink.requestLink(token: share.token, key: share.key, week: week, ownerName: share.ownerName,
                                 survey: SharedSurvey(store.planSurvey(PlanSurvey.feedbackID)), cloud: cloudDelivery)
    }

    // MARK: Kv14 – Antworten automatisch empfangen

    /// What a questionnaire link carries so the page can save the answers itself: the token and this build's CloudKit
    /// environment (TestFlight and the App Store use production; builds from Xcode development). nil while off.
    var cloudDelivery: FeedbackLink.CloudDelivery? {
        guard let webToken else { return nil }
        #if DEBUG
        return FeedbackLink.CloudDelivery(apiToken: webToken, isProduction: false)
        #else
        return FeedbackLink.CloudDelivery(apiToken: webToken, isProduction: true)
        #endif
    }

    /// The link shares whose answers are fetched from iCloud: every questionnaire share that isn't live (a live one is
    /// fetched anyway) – only while the token is set.
    var automaticLinkShares: [OutgoingShare] {
        guard webToken != nil else { return [] }
        return feedbackLinkShares.filter { !$0.publishes }
    }

    /// Saves the pasted token (an empty text turns it off); false for a text that can't be a token.
    @discardableResult
    func setWebToken(_ text: String) -> Bool {
        let clean: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.isEmpty || FeedbackLink.CloudDelivery.isToken(clean) else { return false }
        let store = self.store
        store.withoutUndo { store.setSetting(SettingKeys.shareWebToken, clean) }
        webToken = clean.isEmpty ? nil : clean
        AppLog.info("Sharing: automatic answers \(clean.isEmpty ? "off" : "on")", category: "sharing")
        if webToken != nil { fetchFeedbackSoon(force: true) }
        return true
    }

    /// The message with that link („Link schicken“).
    func feedbackMessage(for share: OutgoingShare, week: WeekKey) -> String {
        FeedbackLink.message(link: feedbackLink(for: share, week: week), week: week)
    }

    /// „Person hinzufügen“ of „Rückmeldung per Link“: a share that shares nothing – only its token and key, for the link.
    @discardableResult
    func startFeedbackShare(partnerLabel: String, ownerName: String, now: Date = Date()) -> OutgoingShare {
        startShare(partnerLabel: partnerLabel, ownerName: ownerName, scope: .none, mode: .feedback, now: now)
    }

    /// An answer link opened or pasted: finds the share by its token, opens the answers with its key and takes them like
    /// fetched feedback – signed with the share's label, checked against the questionnaire, stored (or offered when the
    /// week has other answers). Answers that arrive late still count (they rescore the closed week).
    func importAnswer(_ answer: FeedbackLink.Answer, now: Date = Date()) -> FeedbackLinkImport {
        guard let share = allOutgoing.first(where: { $0.token == answer.token && $0.deletedAt == nil }) else { return .unknownShare }
        let name: String = ShareTexts.displayName(share.partnerLabel)
        guard share.isActive else { return .ended(name: name) }
        let opened: ShareFeedback
        do {
            opened = try answer.feedback(key: share.key, cipher: CryptoKitShareCipher())
        } catch {
            AppLog.notice("Sharing: an answer link couldn't be opened", category: "sharing")
            return .damaged
        }
        let feedback: ShareFeedback = opened.signed(as: share.partnerLabel)
        let week: WeekKey = feedback.week
        guard FeedbackLink.accepts(week: week, today: DayKey.today()) else { return .wrongWeek(name: name, week: week) }
        let store = self.store
        let survey: PlanSurvey = store.planSurvey(PlanSurvey.feedbackID)
        guard let checked = feedback.validated(survey: survey, slotWeek: week) else { return .damaged }
        var got: [ShareFeedback] = received[share.id] ?? []
        got.removeAll { $0.week == week }
        got.append(checked)
        received[share.id] = got.sorted { $0.week > $1.week }
        let existing: PlanSurveyAnswers? = store.record(
            PlanSurveyAnswers.self, key: PlanSurveyAnswers.key(week: week, surveyID: PlanSurvey.feedbackID))
        let result: FeedbackLinkImport
        switch checked.merge(into: existing, survey: survey, slotWeek: week, now: now) {
        case .store(let record):
            store.withoutUndo { _ = store.save(record) }
            offers.removeAll { $0.shareID == share.id && $0.week == week }
            result = .stored(shareID: share.id, name: name, week: week)
        case .offer(let record):
            // Opened on purpose: offered again even when an older one was dismissed.
            offers.removeAll { $0.shareID == share.id && $0.week == week }
            offers.append(ShareFeedbackOffer(shareID: share.id, fromName: checked.fromName, feedback: checked, record: record))
            result = .offered(shareID: share.id, name: name, week: week)
        case .unchanged:
            result = .unchanged(shareID: share.id, name: name, week: week)
        }
        AppLog.info("Sharing: an answer link was taken", category: "sharing")
        return result
    }

    /// The answers of `share`'s person for `week` (the overview after an answer link).
    func feedback(_ share: OutgoingShare, week: WeekKey) -> ShareFeedback? {
        receivedFeedback(share).first { $0.week == week }
            ?? offers.first { $0.shareID == share.id && $0.week == week }?.feedback
    }

    /// The feedback fetched for `week` from every share (step 3 of the planning).
    func receivedFeedback(week: WeekKey) -> [ShareFeedback] {
        received.values.flatMap { $0 }.filter { $0.week == week }.sorted { $0.sentAt > $1.sentAt }
    }

    /// The offers for `week` (step 3 of the planning).
    func pendingOffers(week: WeekKey) -> [ShareFeedbackOffer] {
        offers.filter { $0.week == week }
    }

    /// "Übernehmen": the feedback replaces the week's answers (the person's own choice – it can be undone).
    func acceptOffer(_ offer: ShareFeedbackOffer) {
        store.save(offer.record)
        device.dismiss(offer.id)
        offers.removeAll { $0.id == offer.id }
    }

    /// "Nicht übernehmen": not offered again on this device (a newer feedback is).
    func dismissOffer(_ offer: ShareFeedbackOffer) {
        device.dismiss(offer.id)
        offers.removeAll { $0.id == offer.id }
    }

    // MARK: Other side – invites

    /// What `invite` is to this person: new, followed already, or their own.
    func check(_ invite: ShareInvite) -> ShareInviteCheck {
        if allOutgoing.contains(where: { $0.token == invite.token }) { return .own }
        if let existing = incoming.first(where: { $0.id == invite.token }) { return .following(existing) }
        return .new
    }

    /// "Annehmen": follows `invite` (`share.in.<token>`), signing feedback with `myName`, and fetches it. An invite
    /// followed already keeps its record (a new name replaces the old). Nil for this person's own invite.
    @discardableResult
    func addInvite(_ invite: ShareInvite, myName: String, now: Date = Date()) -> IncomingShare? {
        guard check(invite) != .own else { return nil }
        let store = self.store
        var record: IncomingShare
        if let existing = store.record(IncomingShare.self, key: SettingKeys.shareIn + invite.token), existing.isActive {
            record = existing
            let name: String = ShareInvite.cleanName(myName)
            if !name.isEmpty { record.myName = name }
            if !invite.name.isEmpty { record.ownerName = invite.name }
            record.key = invite.key
        } else {
            record = IncomingShare(invite: invite, myName: myName, now: now)
        }
        store.withoutUndo { _ = store.save(record) }
        AppLog.info("Sharing: an invite was accepted", category: "sharing")
        reload()
        let saved: IncomingShare = incoming.first { $0.id == invite.token } ?? record
        Task { @MainActor [weak self] in
            await self?.refresh(saved, force: true)
        }
        return saved
    }

    /// "Dein Name für Rückmeldungen".
    func setMyName(_ share: IncomingShare, name: String) {
        var copy: IncomingShare = share
        copy.myName = ShareInvite.cleanName(name)
        guard copy.myName != share.myName else { return }
        let store = self.store
        store.withoutUndo { _ = store.save(copy) }
        reload()
    }

    /// "Entfernen": no longer followed – what this device fetched goes, and every feedback this person can have sent through
    /// it is deleted (from any of their devices: every week since following it). A deletion that fails is retried at the
    /// next start and refresh.
    func removeIncoming(_ share: IncomingShare, now: Date = Date()) async {
        let sent: [WeekKey] = followed[share.id]?.sent.map(\.week) ?? []
        let store = self.store
        let removed: IncomingShare = share.removed(now: now)
        store.withoutUndo { _ = store.save(removed) }
        followed[share.id] = nil
        cache.write(followed)
        statuses[ShareService.statusKey(share)] = nil
        AppLog.info("Sharing: a followed share was removed", category: "sharing")
        reload()
        await deleteFeedback(feedbackNames(share, sent: sent))
    }

    /// The `fb-<week>` records this person can have written for `share`: every week from the one before following it up
    /// to the week after this one (the owner's running week may be ahead), at most five years – missing ones count as
    /// deleted, and only this person's own can be deleted.
    private func feedbackNames(_ share: IncomingShare, sent: [WeekKey]) -> [String] {
        let current: WeekKey = DayKey.today().week
        let first: WeekKey = DayKey(date: share.addedAt, timeZone: TimeZone(identifier: "UTC") ?? .current).week.adding(weeks: -1)
        let oldest: WeekKey = max(first, current.adding(weeks: -SharePublishPlan.cleanUpWeeks))
        var weeks = Set<WeekKey>(sent)
        var week: WeekKey = current.adding(weeks: 1)
        while week >= oldest {
            weeks.insert(week)
            week = week.adding(weeks: -1)
        }
        return weeks.sorted().map { (shown: WeekKey) -> String in codec.recordName(token: share.token, slot: .feedback(shown)) }
    }

    /// `deleteFeedback` in a task of its own (a share removed on another device, seen in `reload`).
    private func deleteSentFeedbackSoon(_ share: IncomingShare, sent: [WeekKey]) {
        guard cloud != nil else { return }
        let names: [String] = feedbackNames(share, sent: sent)
        Task { @MainActor [weak self] in
            await self?.deleteFeedback(names)
        }
    }

    /// Deletes feedback records (and those whose deletion failed before); what fails again is kept for the next try –
    /// unless trying again can't help.
    private func deleteFeedback(_ names: [String]) async {
        guard let cloud else { return }
        let all: [String] = Array(Set(names + device.pendingFeedbackDeletes)).sorted()
        guard !all.isEmpty else { return }
        do {
            try await cloud.delete(all)
            device.pendingFeedbackDeletes = []
        } catch {
            let problem = ShareProblem(error)
            device.pendingFeedbackDeletes = problem.canRetry ? all : []
            AppLog.notice("Sharing: the feedback sent couldn't be deleted (\(problem.title)), \(problem.canRetry ? "kept for later" : "given up")",
                          category: "sharing")
        }
    }

    /// The feedback deletions that failed before, again (start, refresh).
    func retryFeedbackDeletesSoon() {
        guard cloud != nil, !device.pendingFeedbackDeletes.isEmpty else { return }
        Task { @MainActor [weak self] in
            await self?.deleteFeedback([])
        }
    }

    // MARK: Other side – reading

    /// Every followed share, at most every 15 minutes each unless `force`.
    func refreshIncoming(force: Bool = false) async {
        if !device.pendingFeedbackDeletes.isEmpty { await deleteFeedback([]) }
        for share in incoming {
            await refresh(share, force: force)
        }
    }

    /// Fetches one followed share: `meta` and `now`, then the weeks the meta lists that this device lacks (and last week
    /// again – it may have been closed since; every week again when the share changed: a narrower scope takes back what
    /// the older weeks showed). Ended (the meta says so, or it is gone after this device saw it): "Geteilt beendet", the
    /// weeks go. No meta that this device never saw: the owner's first upload hasn't landed – "Noch nichts da", never
    /// ended. At most every 15 minutes unless `force` (opening the view, pull to refresh). Without iCloud in this build:
    /// the status says so (no endless spinner).
    func refresh(_ share: IncomingShare, force: Bool = false, now: Date = Date()) async {
        guard share.isActive else { return }
        let key: String = ShareService.statusKey(share)
        guard let cloud else {
            updateStatus(key) { (status: inout ShareStatus) in status.problem = ShareProblem(ShareCloudError.unavailable) }
            return
        }
        guard share.invite != nil else {
            updateStatus(key) { (status: inout ShareStatus) in status.problem = ShareProblem(ShareError.invalidInvite) }
            return
        }
        var entry: FollowedShare = followed[share.id] ?? FollowedShare()
        guard force || SharePublishPlan.isDue(last: entry.fetchedAt, now: now, interval: SharePublishPlan.refreshInterval) else { return }
        guard !inFlight.contains(key) else { return }
        inFlight.insert(key)
        defer { inFlight.remove(key) }
        updateStatus(key) { (status: inout ShareStatus) in status.isWorking = true }
        do {
            let metaName: String = codec.recordName(token: share.token, slot: .meta)
            let nowName: String = codec.recordName(token: share.token, slot: .now)
            let first: [String: ShareCloudValue] = try await cloud.fetch([metaName, nowName])
            var meta: ShareMeta? = nil
            if let text = first[metaName]?.text { meta = try codec.payload(ShareMeta.self, from: text, key: share.key) }
            let seenBefore: Bool = entry.meta != nil || entry.current != nil || !entry.weeks.isEmpty
            switch ShareMeta.followState(meta, seenBefore: seenBefore) {
            case .waiting:
                let problem: ShareProblem = ShareProblem.waiting(ownerName(of: share))
                updateStatus(key) { (status: inout ShareStatus) in
                    status.isWorking = false
                    status.problem = problem
                }
                return
            case .ended:
                entry.meta = meta
                entry.ended = true
                entry.current = nil
                entry.weeks = []
            case .active:
                var current: SharedWeekSnapshot? = nil
                if let text = first[nowName]?.text { current = try codec.payload(SharedWeekSnapshot.self, from: text, key: share.key) }
                let changed: Bool = meta.map { (fresh: ShareMeta) -> Bool in ShareMeta.scopeChanged(from: entry.meta, to: fresh) } ?? false
                // Weeks made before the share last changed hold the old scope: they go and are fetched again.
                let cached: [SharedWeekSnapshot] = entry.weeks.filter { (snapshot: SharedWeekSnapshot) -> Bool in
                    !(meta?.isStale(snapshot) ?? false)
                }
                let weeks: [SharedWeekSnapshot] = try await fetchWeeks(share, meta: meta, current: current, cached: cached,
                                                                       refetchAll: changed, cloud: cloud)
                entry.meta = meta
                entry.ended = false
                entry.current = current
                entry.weeks = weeks
            }
            entry.fetchedAt = now
            followed[share.id] = entry
            cache.write(followed)
            updateStatus(key) { (status: inout ShareStatus) in
                status.isWorking = false
                status.problem = nil
                status.lastUpdate = now
            }
        } catch {
            let problem = ShareProblem(error, action: .read)
            updateStatus(key) { (status: inout ShareStatus) in
                status.isWorking = false
                status.problem = problem
            }
            AppLog.notice("Sharing: refreshing a followed share failed (\(problem.title))", category: "sharing")
        }
    }

    /// The weeks before the running one: those cached that the meta still lists, the missing ones and last week fetched
    /// (`refetchAll`: every listed week). A week still made before the share last changed isn't kept.
    private func fetchWeeks(_ share: IncomingShare, meta: ShareMeta?, current: SharedWeekSnapshot?, cached: [SharedWeekSnapshot],
                            refetchAll: Bool, cloud: any ShareCloud) async throws -> [SharedWeekSnapshot] {
        let listed: [WeekKey] = meta?.weeks ?? []
        let shown: [WeekKey] = Array(listed.sorted(by: >).prefix(SharePublishPlan.keptWeeks))
        let currentWeek: WeekKey? = current?.week
        let previous: WeekKey = (currentWeek ?? DayKey.today().week).adding(weeks: -1)
        var kept: [SharedWeekSnapshot] = cached.filter { (snapshot: SharedWeekSnapshot) -> Bool in
            shown.contains(snapshot.week) && snapshot.week != currentWeek
        }
        let wanted: [WeekKey] = shown.filter { (week: WeekKey) -> Bool in
            week != currentWeek && (refetchAll || week == previous || !kept.contains(where: { $0.week == week }))
        }
        guard !wanted.isEmpty else { return kept.sorted { $0.week > $1.week } }
        var names: [WeekKey: String] = [:]
        for week in wanted { names[week] = codec.recordName(token: share.token, slot: .week(week)) }
        let fetched: [String: ShareCloudValue] = try await cloud.fetch(Array(names.values))
        for week in wanted {
            guard let name = names[week], let text = fetched[name]?.text else {
                // Gone online: not kept either when everything was fetched again.
                if refetchAll { kept.removeAll { $0.week == week } }
                continue
            }
            do {
                let snapshot: SharedWeekSnapshot = try codec.payload(SharedWeekSnapshot.self, from: text, key: share.key)
                guard snapshot.week == week else { continue }
                kept.removeAll { $0.week == week }
                if meta?.isStale(snapshot) ?? false { continue }
                kept.append(snapshot)
            } catch ShareError.newerVersion {
                throw ShareError.newerVersion
            } catch {
                // One damaged week doesn't hide the others.
                AppLog.notice("Sharing: a shared week couldn't be opened", category: "sharing")
            }
        }
        return kept.sorted { $0.week > $1.week }
    }

    /// What this device fetched of `share`; nil before the first fetch.
    func followedShare(_ share: IncomingShare) -> FollowedShare? {
        followed[share.id]
    }

    /// The followed share with `id` (its token) – for a sheet that holds the id.
    func incomingShare(id: String) -> IncomingShare? {
        incoming.first { $0.id == id }
    }

    /// One of this person's shares by id.
    func outgoingShare(id: String) -> OutgoingShare? {
        outgoing.first { $0.id == id }
    }

    /// The share of this person an invite belongs to (one Apple ID on iPhone and Mac: the own link).
    func ownShare(token: String) -> OutgoingShare? {
        outgoing.first { $0.token == token }
    }

    /// The followed person's name: as their meta says, else as the invite said ("Jemand" without one).
    func ownerName(of share: IncomingShare) -> String {
        let fromMeta: String = followed[share.id]?.meta?.ownerName ?? ""
        return ShareTexts.displayName(fromMeta.isEmpty ? share.ownerName : fromMeta)
    }

    /// "Geteilt beendet" – the meta is missing or says so (only once fetched).
    func isEnded(_ share: IncomingShare) -> Bool {
        followed[share.id]?.ended ?? false
    }

    /// The questionnaire the followed person asks ("Rückmeldung geben"); nil before the meta is fetched.
    func survey(of share: IncomingShare) -> SharedSurvey? {
        followed[share.id]?.meta?.survey
    }

    /// The feedback this device sent for `week` ("Gesendet ✓ – ändern").
    func sentFeedback(_ share: IncomingShare, week: WeekKey) -> ShareFeedback? {
        followed[share.id]?.sentFeedback(week)
    }

    /// "Senden": answers the followed person's questionnaire for `week` (`fb-<week>`, signed with `myName`). Needs iCloud
    /// signed in; false when nothing was sent (the status says why).
    @discardableResult
    func sendFeedback(_ share: IncomingShare, week: WeekKey, answers: [String: PlanSurveyAnswers.Answer], now: Date = Date()) async -> Bool {
        let key: String = ShareService.statusKey(share)
        guard let cloud else {
            updateStatus(key) { (status: inout ShareStatus) in status.problem = ShareProblem(ShareCloudError.unavailable) }
            return false
        }
        guard share.isActive else { return false }
        guard let survey = followed[share.id]?.meta?.survey else {
            updateStatus(key) { (status: inout ShareStatus) in status.problem = ShareProblem.noQuestions }
            return false
        }
        let feedback = ShareFeedback(week: week, survey: survey, fromName: share.myName, answers: answers, sentAt: now)
        guard feedback.hasAnswers else { return false }
        updateStatus(key) { (status: inout ShareStatus) in status.isWorking = true }
        do {
            let value: String = try codec.value(feedback, key: share.key)
            try await cloud.save([codec.recordName(token: share.token, slot: .feedback(week)): value])
            var entry: FollowedShare = followed[share.id] ?? FollowedShare()
            entry.sent.removeAll { $0.week == week }
            entry.sent.append(feedback)
            followed[share.id] = entry
            cache.write(followed)
            updateStatus(key) { (status: inout ShareStatus) in
                status.isWorking = false
                status.problem = nil
            }
            AppLog.info("Sharing: feedback sent (\(feedback.answers.count) answer(s))", category: "sharing")
            return true
        } catch {
            let problem = ShareProblem(error, action: .send)
            updateStatus(key) { (status: inout ShareStatus) in
                status.isWorking = false
                status.problem = problem
            }
            AppLog.notice("Sharing: sending feedback failed (\(problem.title))", category: "sharing")
            return false
        }
    }

    // MARK: The demo

    /// The demo's own share (with Sam) – `-DemoScreen share-invite` shows its invite.
    var demoOutgoing: OutgoingShare? {
        guard isDemo else { return nil }
        return outgoing.first { $0.id == ShareDemo.outgoingID }
    }

    /// The demo's followed share (Alex) – `share-partner`, `share-feedback`.
    var demoIncoming: IncomingShare? {
        guard isDemo, let demoIncomingID else { return nil }
        return incoming.first { $0.id == demoIncomingID }
    }

    /// The demo's and the practice page's canned shares: records in the in-memory store, Alex's week in the demo cloud
    /// and in the device's cache, Sam's feedback fetched – never online.
    private func prepareDemo() {
        guard let demo = cloud as? DemoShareCloud else { return }
        let now = Date()
        let today: DayKey = DayKey.today()
        let seeded: ShareDemo.Seeded = ShareDemo.seed(store: store, codec: codec, cloud: demo, today: today, now: now)
        demoIncomingID = seeded.incoming.id
        followed[seeded.incoming.id] = seeded.followed
        if let feedback = seeded.feedback { received[seeded.outgoing.id] = [feedback] }
        device.setLastPublished(now.addingTimeInterval(-5 * 60), for: seeded.outgoing.id)
        device.setPublished([today.week, today.week.adding(weeks: -1)], for: seeded.outgoing.id)
        reload()
    }

    // MARK: Helpers

    private func updateStatus(_ key: String, _ change: (inout ShareStatus) -> Void) {
        var status: ShareStatus = statuses[key] ?? ShareStatus()
        change(&status)
        if statuses[key] != status { statuses[key] = status }
    }
}
