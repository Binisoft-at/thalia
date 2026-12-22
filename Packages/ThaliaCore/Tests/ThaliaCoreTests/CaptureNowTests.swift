import Foundation
import Testing
@testable import ThaliaCore

/// v18: "Erfassen" knows what is due now – fixed minute values, no clock.
@Suite("v18 capture focus")
struct CaptureNowFocusTests {
    /// 21:45, the default evening reminder.
    let reminder = 21 * 60 + 45

    func captureNowFocus(_ minutes: Int, reminder: Int? = 21 * 60 + 45, closed: Bool = false, yesterday: Int = 0,
                         open: Int = 0, values: Int = 0) -> CaptureFocus {
        CaptureNow.focus(minutesNow: minutes, eveningReminderMinutes: reminder, isDayClosed: closed,
                         yesterdayOpen: yesterday, openCount: open, missingValues: values)
    }

    @Test func eveningStartsNinetyMinutesBeforeTheReminder() {
        #expect(CaptureNow.eveningStart(reminderMinutes: reminder) == 20 * 60 + 15)
        #expect(captureNowFocus(20 * 60 + 14, open: 3) == .item)
        #expect(captureNowFocus(20 * 60 + 15, open: 3) == .closeDay)
        #expect(captureNowFocus(23 * 60 + 50) == .closeDay)
    }

    @Test func withoutAReminderTheEveningStartsAtEight() {
        #expect(CaptureNow.eveningStart(reminderMinutes: nil) == 20 * 60)
        #expect(captureNowFocus(19 * 60 + 59, reminder: nil) == .note)
        #expect(captureNowFocus(20 * 60, reminder: nil) == .closeDay)
        // A reminder after midnight belongs to the night: 20:00 as without one.
        #expect(CaptureNow.eveningStart(reminderMinutes: 30) == 20 * 60)
    }

    @Test func aClosedDayIsNeverSuggestedAgain() {
        #expect(captureNowFocus(22 * 60, closed: true, open: 2) == .item)
        #expect(captureNowFocus(22 * 60, closed: true) == .note)
    }

    @Test func yesterdayInTheMorningOnly() {
        #expect(captureNowFocus(7 * 60, yesterday: 4, open: 6) == .catchUpYesterday)
        #expect(captureNowFocus(10 * 60 + 59, yesterday: 1) == .catchUpYesterday)
        #expect(captureNowFocus(11 * 60, yesterday: 4, open: 6) == .item)
        #expect(captureNowFocus(7 * 60, yesterday: 0, open: 6) == .item)
    }

    @Test func openPointsBeforeValuesBeforeANote() {
        #expect(captureNowFocus(14 * 60, open: 2, values: 3) == .item)
        #expect(captureNowFocus(14 * 60, open: 0, values: 3) == .measure)
        #expect(captureNowFocus(14 * 60) == .note)
        // The brief's call without values.
        let plain: CaptureFocus = CaptureNow.focus(minutesNow: 14 * 60, eveningReminderMinutes: nil, isDayClosed: false,
                                                   yesterdayOpen: 0, openCount: 0)
        #expect(plain == .note)
    }

    @Test func chipsFollowTheFocusAndStopAtFive() {
        let items: [String] = ["Atemübung", "Lesen", "Spaziergang"]
        let values: [String] = ["Gewicht", "Wasser", "Schlaf"]
        #expect(CaptureNow.chipOrder(focus: .item, items: items, values: values)
                == ["Atemübung", "Lesen", "Spaziergang", "Gewicht", "Wasser"])
        #expect(CaptureNow.chipOrder(focus: .measure, items: items, values: values)
                == ["Gewicht", "Wasser", "Schlaf", "Atemübung", "Lesen"])
        #expect(CaptureNow.chipOrder(focus: .closeDay, items: [], values: values, limit: 2) == ["Gewicht", "Wasser"])
        #expect(CaptureNow.chipOrder(focus: .note, items: [String](), values: [String]()).isEmpty)
    }
}
