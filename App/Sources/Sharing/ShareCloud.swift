import Foundation
import CloudKit
import BinisoftKit
import ThaliaCore

// Kv12 wave 3 – "Teilen und Rechenschaft": where the sealed payloads live. The live share uses the app's own container's
// PUBLIC database (`iCloud.at.binisoft.thalia`, already entitled), record type `CD_AppSetting` (in Production since 1.0)
// with only `CD_key` ("x"), `CD_value` ("a1:" + sealed payload) and `CD_modifiedAt` – Production would refuse any other
// field. Nothing is ever queried (`CD_key` has no index): records are fetched, saved (`.allKeys`) and deleted by their ID
// only, at most 400 IDs per operation. Roles from the schema: everybody reads (also without iCloud), a signed-in account
// creates, the creator writes – the owner keeps their snapshots, the other person their feedback.
//
// `DemoShareCloud` holds everything in memory – `-Demo` (CI screenshots), the tour's practice page – and never goes online.

// MARK: - Values and errors

/// One public record as fetched: its `CD_value`, or nothing under that name.
enum ShareCloudValue: Equatable, Sendable {
    case value(String)
    /// No record with that name (never written, deleted, or `CD_value` empty).
    case missing

    /// The `CD_value`; nil when missing.
    var text: String? {
        if case .value(let text) = self { return text }
        return nil
    }
}

/// What went wrong talking to iCloud – German texts for the error cards ("du" form), each with one sentence of what to do.
enum ShareCloudError: Error, Equatable, Sendable, LocalizedError {
    /// No iCloud account on this device: reading works, writing (publishing, feedback) doesn't.
    case notSignedIn
    /// The account is there but can't be used right now (being set up, signed out meanwhile).
    case accountUnavailable
    /// No network, or the connection broke.
    case offline
    /// iCloud takes no more data.
    case quotaFull
    /// iCloud refused the data (`serverRejectedRequest`, `invalidArguments`, a constraint).
    case rejected
    /// iCloud is busy (rate limit, service unavailable).
    case busy
    /// The record belongs to another iCloud account.
    case notAllowed
    /// No iCloud container in this build (unsigned builds, no entitlement): nothing can be shared.
    case unavailable
    /// Stopped before it finished.
    case cancelled
    /// Anything else.
    case failed

    /// "In iCloud anmelden, um zu teilen", "Keine Verbindung – später erneut" …
    var title: String {
        switch self {
        case .notSignedIn: return "In iCloud anmelden, um zu teilen"
        case .accountUnavailable: return "iCloud gerade nicht verfügbar"
        case .offline: return "Keine Verbindung – später erneut"
        case .quotaFull: return "iCloud nimmt gerade nichts an"
        case .rejected: return "iCloud hat die Daten abgelehnt"
        case .busy: return "iCloud ist gerade ausgelastet"
        case .notAllowed: return "Keine Berechtigung"
        case .unavailable: return "iCloud ist hier nicht verfügbar"
        case .cancelled: return "Abgebrochen"
        case .failed: return "Teilen hat nicht geklappt"
        }
    }

    /// One sentence of what to do.
    var hint: String {
        switch self {
        case .notSignedIn:
            return "Zum Teilen und für Rückmeldungen muss dieses Gerät bei iCloud angemeldet sein (Einstellungen → dein Name)."
        case .accountUnavailable: return "Prüf in den Einstellungen, ob du bei iCloud angemeldet bist, und versuch es dann erneut."
        case .offline: return "Prüf die Verbindung und versuch es dann erneut."
        case .quotaFull: return "Der Speicher für geteilte Daten ist gerade voll. Versuch es später erneut."
        case .rejected: return "Bitte Thalia aktualisieren oder später erneut versuchen."
        case .busy: return "Versuch es in ein paar Minuten erneut."
        case .notAllowed: return "Diese Daten wurden mit einem anderen iCloud-Konto geteilt."
        case .unavailable: return "Teilen braucht iCloud – in dieser Version von Thalia ist es nicht eingerichtet."
        case .cancelled: return "Versuch es erneut."
        case .failed: return "Versuch es später erneut."
        }
    }

    /// Trying again can help (not for a build without iCloud).
    var canRetry: Bool { self != .unavailable && self != .notAllowed }

    var errorDescription: String? { title }

    /// The error of a CloudKit call. `.unknownItem` never gets here: a fetch reads it as `.missing`, a delete as done.
    static func from(_ error: Error) -> ShareCloudError {
        if let mapped = error as? ShareCloudError { return mapped }
        if let ckError = error as? CKError { return from(ckError) }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return .offline }
        if ns.domain == CKErrorDomain, let code = CKError.Code(rawValue: ns.code) { return from(code: code, partial: nil) }
        return .failed
    }

    static func from(_ error: CKError) -> ShareCloudError {
        from(code: error.code, partial: error.partialErrorsByItemID)
    }

    /// The code's meaning; a partial failure is the first per-record error that isn't "missing".
    static func from(code: CKError.Code, partial: [AnyHashable: Error]?) -> ShareCloudError {
        switch code {
        case .notAuthenticated:
            return .notSignedIn
        case .accountTemporarilyUnavailable:
            return .accountUnavailable
        case .networkUnavailable, .networkFailure, .serverResponseLost:
            return .offline
        case .quotaExceeded:
            return .quotaFull
        case .serverRejectedRequest, .invalidArguments, .constraintViolation, .incompatibleVersion:
            return .rejected
        case .requestRateLimited, .serviceUnavailable, .zoneBusy:
            return .busy
        case .permissionFailure:
            return .notAllowed
        case .badContainer, .missingEntitlement, .badDatabase, .managedAccountRestricted:
            return .unavailable
        case .operationCancelled:
            return .cancelled
        case .partialFailure:
            let errors: [Error] = partial.map { Array($0.values) } ?? []
            for item in errors {
                if let ckItem = item as? CKError, ckItem.code == .unknownItem { continue }
                return from(item)
            }
            return .failed
        default:
            return .failed
        }
    }
}

// MARK: - The protocol

/// The public records of the sharing, by record name ("t-" + 40 hex characters, `ShareCodec.recordName`). Fetch, save and
/// delete only – never a query. Each call sends at most `ShareCloudLimits.batch` IDs per operation (more go in several).
@MainActor
protocol ShareCloud: AnyObject {
    /// The `CD_value` of each name – `.missing` for a record that doesn't exist. Throws `ShareCloudError`.
    func fetch(_ names: [String]) async throws -> [String: ShareCloudValue]
    /// Writes each name's `CD_value` (creating or overwriting the record; `CD_key` "x", `CD_modifiedAt` now). Throws
    /// `ShareCloudError`.
    func save(_ values: [String: String]) async throws
    /// Deletes the records (a missing one counts as deleted). Throws `ShareCloudError`.
    func delete(_ names: [String]) async throws
}

enum ShareCloudLimits {
    /// IDs per CloudKit operation (CloudKit takes 400).
    static let batch = 400
    /// `CD_value` characters per save operation – a request stays well below CloudKit's size limit (a value is at most
    /// about 270 000 characters: 200 KB sealed and in base64).
    static let saveBytes = 1_000_000

    /// `items` in groups of at most `size`.
    static func chunks<T>(_ items: [T], size: Int = batch) -> [[T]] {
        guard size > 0, !items.isEmpty else { return items.isEmpty ? [] : [items] }
        var result: [[T]] = []
        var start = 0
        while start < items.count {
            let end: Int = min(start + size, items.count)
            result.append(Array(items[start..<end]))
            start = end
        }
        return result
    }
}

// MARK: - CloudKit

/// The public database of the app's own container. Only for a store that syncs (`StorageMode.containerID`): a build
/// without the iCloud entitlement must never create a `CKContainer`.
@MainActor
final class CloudKitShareCloud: ShareCloud {
    /// The record type – already in Production (the private records of every setting use it).
    static let recordType = "CD_AppSetting"
    /// The only fields ever written: Production refuses unknown ones.
    static let keyField = "CD_key"
    static let valueField = "CD_value"
    static let modifiedField = "CD_modifiedAt"

    let containerID: String

    init(containerID: String) {
        self.containerID = containerID
    }

    private var database: CKDatabase { CKContainer(identifier: containerID).publicCloudDatabase }

    func fetch(_ names: [String]) async throws -> [String: ShareCloudValue] {
        var result: [String: ShareCloudValue] = [:]
        let unique: [String] = Array(Set(names)).sorted()
        for chunk in ShareCloudLimits.chunks(unique) {
            let ids: [CKRecord.ID] = chunk.map { CKRecord.ID(recordName: $0) }
            let fetched: [CKRecord.ID: Result<CKRecord, Error>]
            do {
                fetched = try await database.records(for: ids, desiredKeys: [CloudKitShareCloud.valueField])
            } catch {
                throw CloudKitShareCloud.failure(error, action: "fetch", count: ids.count)
            }
            for id in ids {
                guard let outcome = fetched[id] else {
                    result[id.recordName] = .missing
                    continue
                }
                switch outcome {
                case .success(let record):
                    let text: String = (record[CloudKitShareCloud.valueField] as? String) ?? ""
                    result[id.recordName] = text.isEmpty ? .missing : .value(text)
                case .failure(let error):
                    if CloudKitShareCloud.isMissing(error) {
                        result[id.recordName] = .missing
                    } else {
                        throw CloudKitShareCloud.failure(error, action: "fetch", count: ids.count)
                    }
                }
            }
        }
        return result
    }

    func save(_ values: [String: String]) async throws {
        let names: [String] = values.keys.sorted()
        // Groups by count and size; a group CloudKit still finds too large goes record by record.
        var groups: [[String]] = []
        var current: [String] = []
        var bytes = 0
        for name in names {
            let size: Int = values[name]?.utf8.count ?? 0
            if !current.isEmpty && (current.count >= ShareCloudLimits.batch || bytes + size > ShareCloudLimits.saveBytes) {
                groups.append(current)
                current = []
                bytes = 0
            }
            current.append(name)
            bytes += size
        }
        if !current.isEmpty { groups.append(current) }
        let now = Date()
        for group in groups {
            let records: [CKRecord] = group.map { name in CloudKitShareCloud.record(name: name, value: values[name] ?? "", now: now) }
            do {
                try await saveRecords(records)
            } catch let error as CKError {
                // Only `limitExceeded` arrives here (everything else is a `ShareCloudError` already).
                guard records.count > 1 else { throw CloudKitShareCloud.failure(error, action: "save", count: 1) }
                for record in records {
                    do {
                        try await saveRecords([record])
                    } catch let single as CKError {
                        throw CloudKitShareCloud.failure(single, action: "save", count: 1)
                    }
                }
            }
        }
    }

    func delete(_ names: [String]) async throws {
        let unique: [String] = Array(Set(names)).sorted()
        for chunk in ShareCloudLimits.chunks(unique) {
            let ids: [CKRecord.ID] = chunk.map { CKRecord.ID(recordName: $0) }
            let results: [CKRecord.ID: Result<Void, Error>]
            do {
                results = try await database.modifyRecords(saving: [], deleting: ids, savePolicy: .allKeys, atomically: false).deleteResults
            } catch {
                throw CloudKitShareCloud.failure(error, action: "delete", count: ids.count)
            }
            for (_, result) in results {
                guard case .failure(let error) = result, !CloudKitShareCloud.isMissing(error) else { continue }
                // Another iCloud account's record under that name (someone else with the link wrote it): it can't be
                // deleted from here, and trying again won't change that.
                if (error as? CKError)?.code == .permissionFailure {
                    AppLog.notice("Sharing: a record of another account was left (CKError permissionFailure)", category: "sharing")
                    continue
                }
                throw CloudKitShareCloud.failure(error, action: "delete", count: ids.count)
            }
        }
    }

    /// One save operation. A `limitExceeded` is thrown as it is (the caller splits); anything else as `ShareCloudError`.
    private func saveRecords(_ records: [CKRecord]) async throws {
        let results: [CKRecord.ID: Result<CKRecord, Error>]
        do {
            results = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false).saveResults
        } catch let error as CKError where error.code == .limitExceeded {
            throw error
        } catch {
            CloudKitShareCloud.logRejected(error, records: records)
            throw CloudKitShareCloud.failure(error, action: "save", count: records.count)
        }
        for (_, result) in results {
            if case .failure(let error) = result {
                CloudKitShareCloud.logRejected(error, records: records)
                throw CloudKitShareCloud.failure(error, action: "save", count: records.count)
            }
        }
    }

    /// A new record under `name` with exactly the three fields.
    static func record(name: String, value: String, now: Date) -> CKRecord {
        let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: name))
        record[keyField] = ShareCodec.fieldKey
        record[valueField] = value
        record[modifiedField] = now
        return record
    }

    /// "Not there" – fine for a fetch (`.missing`) and a delete.
    static func isMissing(_ error: Error) -> Bool {
        (error as? CKError)?.code == .unknownItem
    }

    /// The error for the screens, logged in English with the CloudKit code only (never a name, a value or a key).
    static func failure(_ error: Error, action: String, count: Int) -> ShareCloudError {
        let mapped: ShareCloudError = ShareCloudError.from(error)
        let code: String = (error as? CKError).map { "CKError \($0.code.rawValue)" } ?? "\((error as NSError).domain) \((error as NSError).code)"
        AppLog.warning("Sharing: \(action) of \(count) record(s) failed (\(code)) → \(mapped)", category: "sharing")
        return mapped
    }

    /// iCloud refused a save: which fields were sent (their names only) – a field Production doesn't know shows here.
    static func logRejected(_ error: Error, records: [CKRecord]) {
        guard let ckError = error as? CKError else { return }
        let rejected: Bool = ckError.code == .serverRejectedRequest || ckError.code == .invalidArguments
            || (ckError.code == .partialFailure && (ckError.partialErrorsByItemID ?? [:]).values.contains { item in
                let code: CKError.Code? = (item as? CKError)?.code
                return code == .serverRejectedRequest || code == .invalidArguments
            })
        guard rejected else { return }
        let fields: [String] = Array(Set(records.flatMap { $0.allKeys() })).sorted()
        AppLog.warning("Sharing: iCloud rejected a save of type \(recordType) with the fields \(fields.joined(separator: ", "))",
                       category: "sharing")
    }
}

// MARK: - Demo

/// In memory, never online: `-Demo` (CI screenshots), the tour's practice page. Seeded by `ShareDemo` with a share of the
/// demo owner "Alex" (this week and the last of the demo store) and a feedback of "Sam" for the demo's own share.
@MainActor
final class DemoShareCloud: ShareCloud {
    /// Record name → `CD_value`.
    private(set) var values: [String: String]

    init(values: [String: String] = [:]) {
        self.values = values
    }

    /// Adds or replaces records (the demo's canned content).
    func seed(_ more: [String: String]) {
        for (name, value) in more { values[name] = value }
    }

    func fetch(_ names: [String]) async throws -> [String: ShareCloudValue] {
        var result: [String: ShareCloudValue] = [:]
        for name in names {
            if let value = values[name], !value.isEmpty {
                result[name] = .value(value)
            } else {
                result[name] = .missing
            }
        }
        return result
    }

    func save(_ more: [String: String]) async throws {
        seed(more)
    }

    func delete(_ names: [String]) async throws {
        for name in names { values[name] = nil }
    }
}

// MARK: - The demo's canned content

/// The demo's sharing: one share this person started (with "Sam", live, a feedback for last week waiting) and one of
/// "Alex" this person follows, whose snapshots are built from the demo store's current and last week
/// (`SharedWeekSnapshot.make`) – the same path a real share takes, sealed with the real cipher. Fixed tokens and keys
/// (a seeded generator), so the invite's QR code is the same in every screenshot. Sample names only.
@MainActor
enum ShareDemo {
    /// The demo person's own name in their invite.
    static let ownerName = "Kim"
    /// The person the demo shares with (a label).
    static let partnerLabel = "Sam"
    /// The person whose share the demo follows.
    static let followedName = "Alex"
    /// The id of the demo's own share.
    static let outgoingID = "demo-sam"
    /// Kv13: the demo's „Rückmeldung per Link“ person (shares nothing, answers in the browser).
    static let linkPartnerLabel = "Alex"
    static let linkShareID = "demo-alex-link"

    /// What `seed` put into the store and the cloud.
    struct Seeded {
        var outgoing: OutgoingShare
        var incoming: IncomingShare
        /// Alex's records as fetched (`FollowedShare`), for the cache.
        var followed: FollowedShare
        /// Sam's feedback (checked against the demo's questionnaire).
        var feedback: ShareFeedback?
    }

    /// The demo's two shares in the (in-memory) store and their records in `cloud`.
    static func seed(store: TrackerStore, codec: ShareCodec, cloud: DemoShareCloud, today: DayKey, now: Date) -> Seeded {
        var generator = ShareDemoRandom(seed: 0x7A11A)
        let current: WeekKey = today.week
        let last: WeekKey = current.adding(weeks: -1)

        // The share this person started: live with Sam, two weeks ago, the default scope (no names, no notes).
        let ownToken: String = ShareInvite.newToken(using: &generator)
        let ownKey: String = ShareInvite.newKey(using: &generator)
        let created: Date = now.addingTimeInterval(-14 * 86_400)
        let outgoing = OutgoingShare(id: outgoingID, partnerLabel: partnerLabel, ownerName: ownerName, token: ownToken, key: ownKey,
                                     scope: ShareScope(), mode: .live, createdAt: created)

        // Alex's share this person follows: everything with names, measures and PH totals, no notes.
        let alexToken: String = ShareInvite.newToken(using: &generator)
        let alexKey: String = ShareInvite.newKey(using: &generator)
        let incoming = IncomingShare(ownerName: followedName, token: alexToken, key: alexKey, myName: ownerName,
                                     addedAt: now.addingTimeInterval(-10 * 86_400))

        if store.record(OutgoingShare.self, key: outgoing.settingKey) == nil {
            store.withoutUndo { _ = store.save(outgoing) }
        }
        if store.record(IncomingShare.self, key: incoming.settingKey) == nil {
            store.withoutUndo { _ = store.save(incoming) }
        }
        // Kv13: a person who only answers per link, added a week ago.
        let linkShare = OutgoingShare(id: linkShareID, partnerLabel: linkPartnerLabel, ownerName: ownerName,
                                      token: ShareInvite.newToken(using: &generator), key: ShareInvite.newKey(using: &generator),
                                      scope: .none, mode: .feedback, createdAt: now.addingTimeInterval(-7 * 86_400))
        if store.record(OutgoingShare.self, key: linkShare.settingKey) == nil {
            store.withoutUndo { _ = store.save(linkShare) }
        }

        let alexScope = ShareScope(allGoals: true, itemNames: true, notes: false, measures: true, workTotals: true)
        let goals: [GoalRecord] = store.planningGoalRecords()
        // Kv13: the demo's feedback counts half into its first goal's week grade („Zählt für …“).
        var survey: PlanSurvey = store.planSurvey(PlanSurvey.feedbackID)
        if survey.scoreGoalKey.isEmpty, let first = goals.first {
            survey.scoreGoalKey = first.key
            survey.scoreShare = FeedbackScore.defaultShare
            let counted: PlanSurvey = survey
            store.withoutUndo { _ = store.savePlanSurvey(counted) }
        }
        let nowSnapshot: SharedWeekSnapshot = snapshot(store: store, week: current, today: today, scope: alexScope, now: now)
        let lastSnapshot: SharedWeekSnapshot = snapshot(store: store, week: last, today: today, scope: alexScope, now: now)
        let alexShare = OutgoingShare(id: "demo-alex", partnerLabel: ownerName, ownerName: followedName, token: alexToken, key: alexKey,
                                      scope: alexScope, mode: .live, createdAt: created)
        let meta: ShareMeta = ShareMeta.make(share: alexShare, survey: survey, goals: goals, weeks: [current, last], now: now)

        var values: [String: String] = [:]
        func put<P: SharePayload>(_ payload: P, token: String, key: String, slot: ShareSlot) {
            if let value = try? codec.value(payload, key: key) { values[codec.recordName(token: token, slot: slot)] = value }
        }
        put(meta, token: alexToken, key: alexKey, slot: .meta)
        put(nowSnapshot, token: alexToken, key: alexKey, slot: .now)
        put(nowSnapshot, token: alexToken, key: alexKey, slot: .week(current))
        put(lastSnapshot, token: alexToken, key: alexKey, slot: .week(last))

        // Sam's feedback on last week, for the demo's own share.
        let answers: [String: PlanSurveyAnswers.Answer] = [
            "zufrieden": PlanSurveyAnswers.Answer(score: 8, text: "Fast alles geschafft, nur der Freitag ging unter."),
            "zusagen": PlanSurveyAnswers.Answer(yes: true),
            "kontakt": PlanSurveyAnswers.Answer(yes: false, text: "Am Wochenende gern öfter."),
            "positiv": PlanSurveyAnswers.Answer(text: "Die Trainings am Morgen."),
            "achten": PlanSurveyAnswers.Answer(text: "Mehr Pausen zwischen den Terminen."),
        ]
        let feedback = ShareFeedback(week: last, survey: SharedSurvey(survey), fromName: partnerLabel, answers: answers,
                                     sentAt: now.addingTimeInterval(-3 * 3600))
        put(feedback, token: ownToken, key: ownKey, slot: .feedback(last))
        cloud.seed(values)

        var followed = FollowedShare()
        followed.meta = meta
        followed.current = nowSnapshot
        followed.weeks = [lastSnapshot]
        followed.fetchedAt = now.addingTimeInterval(-2 * 60)
        return Seeded(outgoing: outgoing, incoming: incoming, followed: followed,
                      feedback: feedback.validated(survey: survey, slotWeek: last))
    }

    /// A week of the demo store as a share shows it.
    static func snapshot(store: TrackerStore, week: WeekKey, today: DayKey, scope: ShareScope, now: Date) -> SharedWeekSnapshot {
        let context: WeekContext = store.weekContext(for: week, today: today, goalYear: false)
        return ShareSnapshots.make(context: context, scope: scope, ownerName: followedName, now: now)
    }
}

/// SplitMix64 – the demo's fixed tokens and keys (never for a real share: those come from the system's secure generator).
struct ShareDemoRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z: UInt64 = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
