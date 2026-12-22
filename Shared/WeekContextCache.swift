import Foundation
import CoreData
import SwiftData
import os
import ThaliaCore

/// v18 (perf): counters and signpost intervals for the hot paths – how many weeks were built, how often the shared
/// cache answered, how long a build took. Thread-safe (a context may be built off the main thread); Mac debug builds log
/// `dump()` every 10 s ("perf: context builds 4, cache hits 31, …", `LaunchDiagnostics`). The intervals show in
/// Instruments (subsystem "thalia", category "perf").
enum PerfProbe {
    static let signposter = OSSignposter(subsystem: "thalia", category: "perf")
    private static let storage = PerfCounters()

    /// Every counter by name.
    static var counters: [String: Int] { storage.counts() }

    /// Adds one to a counter ("context builds", "cache hits" …).
    static func count(_ key: String) {
        storage.add(key, 1)
    }

    /// One line for the log: "context builds 4, cache hits 31, cache misses 4, … · WeekReader build 4× 120 ms".
    static func dump() -> String {
        let counts: [String: Int] = storage.counts()
        let times: [String: (count: Int, nanoseconds: UInt64)] = storage.times()
        let first: [String] = ["context builds", "cache hits"]
        var parts: [String] = first.map { "\($0) \(counts[$0] ?? 0)" }
        for key in counts.keys.sorted() where !first.contains(key) {
            parts.append("\(key) \(counts[key] ?? 0)")
        }
        var line: String = parts.joined(separator: ", ")
        let timed: [String] = times.keys.sorted().map { key in
            let entry: (count: Int, nanoseconds: UInt64) = times[key] ?? (count: 0, nanoseconds: 0)
            let milliseconds: Int = Int(entry.nanoseconds / 1_000_000)
            return "\(key) \(entry.count)× \(milliseconds) ms"
        }
        if !timed.isEmpty { line += " · " + timed.joined(separator: ", ") }
        return line
    }

    /// Runs `body` inside a signpost interval and adds its time to `name` (count and milliseconds in `dump()`).
    static func interval<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let id: OSSignpostID = signposter.makeSignpostID()
        let state: OSSignpostIntervalState = signposter.beginInterval(name, id: id)
        let started: UInt64 = DispatchTime.now().uptimeNanoseconds
        defer {
            signposter.endInterval(name, state)
            let ended: UInt64 = DispatchTime.now().uptimeNanoseconds
            storage.addTime("\(name)", ended >= started ? ended - started : 0)
        }
        return try body()
    }
}

/// The probe's numbers, behind a lock.
private final class PerfCounters: @unchecked Sendable {
    private let lock = NSLock()
    private var countValues: [String: Int] = [:]
    private var timeValues: [String: (count: Int, nanoseconds: UInt64)] = [:]

    func add(_ key: String, _ amount: Int) {
        lock.lock()
        countValues[key, default: 0] += amount
        lock.unlock()
    }

    func addTime(_ key: String, _ nanoseconds: UInt64) {
        lock.lock()
        let old: (count: Int, nanoseconds: UInt64) = timeValues[key] ?? (count: 0, nanoseconds: 0)
        timeValues[key] = (count: old.count + 1, nanoseconds: old.nanoseconds &+ nanoseconds)
        lock.unlock()
    }

    func counts() -> [String: Int] {
        lock.lock()
        defer { lock.unlock() }
        return countValues
    }

    func times() -> [String: (count: Int, nanoseconds: UInt64)] {
        lock.lock()
        defer { lock.unlock() }
        return timeValues
    }
}

/// v18 (perf): the cache's generation. Every change that can make a kept week out of date moves it on: a save of any
/// model context (`ModelContext.didSave`, and right after `TrackerStore` saved), a finished iCloud import, a remote
/// change of the store, a new day, the Health sharing gate, and a reader that finds unsaved changes. Weeks kept under an
/// older generation are never handed out again. Thread-safe: a save on a background context moves it on at once.
final class WeekCacheGeneration: @unchecked Sendable {
    static let shared = WeekCacheGeneration()

    private let lock = NSLock()
    private var value: Int = 0

    var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func bump() {
        lock.lock()
        value &+= 1
        lock.unlock()
    }
}

/// v18 (perf): one `WeekContext` per week, shared by every `WeekReader` that reads it, instead of a new build in every
/// body. Kept by model context, week, today, goal year and generation, and only handed out when the readers' queries
/// still look the same (the signature: counts and change dates of every query, the inbox, the Health gate). Nothing is
/// kept or handed out while the context has unsaved changes – a ✓ always shows at once. At most 8 weeks are kept (the
/// least recently used goes). The same instance for the same week also lets `WeekContext ==` (`records ===`) skip the
/// children's updates. Kill switch: UserDefaults `perf.cacheOff` true builds every time, as before v18.
@MainActor
final class WeekContextCache {
    static let shared = WeekContextCache()

    /// UserDefaults: true turns the cache off (every reader builds its own week, as before).
    nonisolated static let offKey = "perf.cacheOff"
    /// How many weeks are kept.
    static let capacity = 8

    struct Key: Hashable {
        let context: ObjectIdentifier
        let week: WeekKey
        let today: DayKey
        let goalYear: Bool
        let generation: Int
    }

    private struct Entry {
        let key: Key
        let signature: String
        /// The context the week was read from – an entry of a context that is gone is never handed out (a new context
        /// may get the old one's address).
        weak var owner: ModelContext?
        let value: WeekContext
    }

    /// Least recently used first.
    private var entries: [Entry] = []
    private var observers: [NSObjectProtocol] = []

    private init() {
        observe()
    }

    var isEnabled: Bool {
        !UserDefaults.standard.bool(forKey: WeekContextCache.offKey)
    }

    /// The week as `build` makes it – the kept one when the same context, week, day, goal year, generation and
    /// signature were built before. Without the cache, or with unsaved changes in `modelContext`, `build` runs and
    /// nothing is kept.
    func context(in modelContext: ModelContext, week: WeekKey, today: DayKey, goalYear: Bool,
                 signature: () -> String, build: () -> WeekContext) -> WeekContext {
        guard isEnabled else {
            PerfProbe.count("cache off")
            return PerfProbe.interval("WeekReader build") { build() }
        }
        if modelContext.hasChanges {
            // Unsaved changes: built fresh and not kept; whatever is kept is out of date once they are saved.
            WeekCacheGeneration.shared.bump()
            PerfProbe.count("cache bypass")
            return PerfProbe.interval("WeekReader build") { build() }
        }
        let generation: Int = WeekCacheGeneration.shared.current
        let key = Key(context: ObjectIdentifier(modelContext), week: week, today: today, goalYear: goalYear,
                      generation: generation)
        let sign: String = "g\(generation)|" + signature()
        if let index = entries.firstIndex(where: { $0.key == key && $0.signature == sign && $0.owner === modelContext }) {
            let entry: Entry = entries.remove(at: index)
            entries.append(entry)
            PerfProbe.count("cache hits")
            return entry.value
        }
        let value: WeekContext = PerfProbe.interval("WeekReader build") { build() }
        PerfProbe.count("cache misses")
        // The same week of an older generation or with other queries is never asked for again.
        entries.removeAll { entry in
            entry.owner == nil || (entry.key.context == key.context && entry.key.week == week && entry.key.today == today
                && entry.key.goalYear == goalYear)
        }
        entries.append(Entry(key: key, signature: sign, owner: modelContext, value: value))
        if entries.count > WeekContextCache.capacity {
            entries.removeFirst(entries.count - WeekContextCache.capacity)
        }
        return value
    }

    /// The notifications that move the generation on – delivered on the posting thread, so a save has moved it on
    /// before anything reads again. The import observer is the one `WidgetPublisher.start()` has.
    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { _ in
            WeekCacheGeneration.shared.bump()
        })
        observers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: nil) { _ in
            WeekCacheGeneration.shared.bump()
        })
        observers.append(center.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil) { _ in
            WeekCacheGeneration.shared.bump()
        })
        observers.append(center.addObserver(forName: HealthShareGate.changed, object: nil, queue: nil) { _ in
            WeekCacheGeneration.shared.bump()
        })
        observers.append(center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: nil
        ) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event else { return }
            // Only a finished import brings other devices' changes.
            if event.type == .import && event.endDate != nil {
                WeekCacheGeneration.shared.bump()
            }
        })
    }

    /// "12:4711" – a query's count and the sum of its records' change dates (bit patterns, so any change of any date
    /// changes it, in any order).
    nonisolated static func fingerprint<T>(_ records: [T], _ date: KeyPath<T, Date>) -> String {
        var total: UInt64 = 0
        for record in records {
            total = total &+ record[keyPath: date].timeIntervalSinceReferenceDate.bitPattern
        }
        return "\(records.count):\(total)"
    }
}
