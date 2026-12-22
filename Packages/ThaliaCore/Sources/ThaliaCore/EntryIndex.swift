import Foundation

/// v18 (perf): values grouped by a key once, so a lookup per row, day or code is one dictionary access instead of a
/// scan over every value. Each bucket keeps the input order: `index[key]` is exactly `values.filter { key($0) == key }`
/// and `index.first(key)` exactly `values.first { key($0) == key }` – a screen that switches to it shows the same.
public struct EntryIndex<Key: Hashable, Value> {
    private let buckets: [Key: [Value]]
    /// How many values were indexed.
    public let count: Int

    public init(_ values: [Value], key: (Value) -> Key) {
        var grouped: [Key: [Value]] = [:]
        for value in values {
            grouped[key(value), default: []].append(value)
        }
        buckets = grouped
        count = values.count
    }

    /// The values with this key, in input order; empty for a key no value has.
    public subscript(_ key: Key) -> [Value] {
        buckets[key] ?? []
    }

    /// The first value with this key (input order), nil without one.
    public func first(_ key: Key) -> Value? {
        buckets[key]?.first
    }

    /// At least one value has this key.
    public func contains(_ key: Key) -> Bool {
        buckets[key] != nil
    }

    /// The keys that have values (no order).
    public var keys: Set<Key> {
        Set(buckets.keys)
    }

    public var isEmpty: Bool { count == 0 }
}

extension EntryIndex: Sendable where Key: Sendable, Value: Sendable {}

/// v18 (perf): a measure's code and a day – the key of a week's entries by code and day.
public struct CodeDay: Hashable, Sendable {
    public let code: String
    public let day: DayKey

    public init(code: String, day: DayKey) {
        self.code = code
        self.day = day
    }
}

extension Measures {
    /// `dayValue` through indexes: only the code's entries of the day and the day's blocks are handed on, in their
    /// order – `dayValue` filters exactly those, so the value is the same as with every entry and block of the week.
    public static func dayValue(_ measure: MeasureRecord, on day: DayKey, entries: EntryIndex<CodeDay, EntryRecord>,
                                work: EntryIndex<DayKey, WorkRecord>) -> Double? {
        dayValue(measure, on: day, entries: entries[CodeDay(code: measure.code, day: day)], work: work[day])
    }

    /// `weekValue` through an index by code: only the code's entries are handed on, in their order – the same value as
    /// with every entry of the week.
    public static func weekValue(_ measure: MeasureRecord, days: [DayKey], entries: EntryIndex<String, EntryRecord>,
                                 work: [WorkRecord]) -> Double? {
        weekValue(measure, days: days, entries: entries[measure.code], work: work)
    }
}
