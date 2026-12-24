import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3: the private sharing records – JSON round trips with unknown fields (also inside the scope), keys, the
// defaults of a scope, and that `share.` keys never reach a backup, `record` rows, the trash purge or a week's queries.

@Suite("Kv12 sharing: the private records")
struct SharingRecordsTests {
    @Test func prefixesStayOutOfBackupsExportsAndWeeks() {
        #expect(SettingKeys.shareOut == "share.out." && SettingKeys.shareIn == "share.in." && SettingKeys.sharing == ["share.out.", "share.in."])
        for prefix in SettingKeys.sharing {
            #expect(!SettingKeys.all.contains(prefix) && !SettingKeys.records.contains(prefix), "\(prefix)")
        }
        let outgoing = OutgoingShare(id: "abc", partnerLabel: "Sam", ownerName: "Alex", token: ShrInviteFixture.token, key: ShrInviteFixture.key)
        let incoming = IncomingShare(ownerName: "Kim", token: ShrInviteFixture.token, key: ShrInviteFixture.key)
        let keys = [outgoing.settingKey, incoming.settingKey]
        #expect(keys == ["share.out.abc", "share.in.\(ShrInviteFixture.token)"])
        for key in keys {
            #expect(SettingKeys.isSharing(key) && !SettingKeys.isV10(key) && !PlanCSV.isBackupSetting(key), "\(key)")
            #expect(SettingKeys.week(of: key) == nil && SettingKeys.day(of: key) == nil, "\(key)")
            // No prefix query of the backup, the record rows, the plain settings or the Health sharing finds them.
            for prefix in SettingKeys.all + SettingKeys.records + PlanCSV.plainSettings + [HealthShare.prefix, ArchiveWeek.settingPrefix] {
                #expect(!key.hasPrefix(prefix), "\(key) under \(prefix)")
            }
        }
        #expect(!SettingKeys.isSharing("plan.answer.2027-W01.rueckmeldung") && !SettingKeys.isSharing("share"))
    }

    @Test func scopeDefaultsKeepPersonalTextOff() {
        let scope = ShareScope()
        #expect(scope.allGoals && scope.goalKeys.isEmpty && !scope.itemNames && !scope.notes && scope.measures && scope.workTotals)
        #expect(scope.includes(goal: "7") && !scope.sharesNothing)
        let selection = ShareScope(allGoals: false, goalKeys: ["3", "1"])
        #expect(selection.includes(goal: "1") && !selection.includes(goal: "2"))
        #expect(ShareScope(allGoals: false).sharesNothing)
        // A record without a scope reads the defaults.
        #expect(ShareScope(fields: [:]) == scope)
        #expect(scope.summaryLines(goals: ShrFixture.goals) == [
            "Alle Jahresziele", "Punkte ohne Namen (Punkt 1, Punkt 2 …)", "Messwerte mit Ziel und Ist", "Keine Notizen",
            "Power-Hours als Summe", "Nie geteilt: Reflexionen, Antworten und Werte aus Apple Health",
        ])
        let lines = ShareScope(allGoals: false, goalKeys: ["3", "1", "9"], itemNames: true, notes: true, measures: false, workTotals: false)
            .summaryLines(goals: ShrFixture.goals)
        #expect(lines.prefix(5) == ["Ziele: Fitness, Projekte", "Punkte mit Namen", "Keine Messwerte", "Notizen", "Keine Power-Hours"])
        #expect(ShareScope(allGoals: false, goalKeys: ["9"]).summaryLines(goals: ShrFixture.goals).first == "Keine Ziele ausgewählt")
    }

    @Test func outgoingShareRoundTripsAndKeepsUnknownFields() throws {
        let json = """
        {"v":2,"id":"s1","partnerLabel":"Sam","ownerName":"Alex","token":"\(ShrInviteFixture.token)","key":"\(ShrInviteFixture.key)",
         "mode":"gruppe","farbe":"blau","scope":{"allGoals":false,"goalKeys":["1","1"," 3 ",4],"itemNames":"ja","zukunft":1},
         "createdAt":"2026-12-20T10:00:00.000Z","modifiedAt":"2026-12-21T10:00:00.000Z"}
        """
        let share = try #require(OutgoingShare(settingValue: json))
        #expect(share.id == "s1" && share.partnerLabel == "Sam" && share.ownerName == "Alex" && share.isActive)
        // An unknown mode reads as live and is kept; the scope reads tolerantly and keeps its unknown field.
        #expect(share.mode == .live && share.modeText == "gruppe" && share.publishes)
        #expect(!share.scope.allGoals && share.scope.goalKeys == ["1", "3", "4"] && share.scope.itemNames && !share.scope.notes)
        #expect(share.scope.unknown["zukunft"] == .number(1))
        let again = try #require(OutgoingShare(settingValue: share.settingValue))
        #expect(again == share)
        let object = try #require(JSONText.object(share.settingValue))
        #expect(object["farbe"] == .string("blau") && object["v"] == .number(2) && object["scope"]?.objectValue?["zukunft"] == .number(1))
        // The id from the key when the JSON lacks it; a report share has no invite.
        let bare = try #require(OutgoingShare(settingValue: #"{"mode":"report"}"#, key: "share.out.x9"))
        #expect(bare.id == "x9" && bare.mode == .report && bare.invite == nil && !bare.publishes)
        #expect(OutgoingShare.Mode.allCases.map(\.label) == ["Live in Thalia", "Wochenbericht per Nachricht"])
    }

    @Test func endingAShareStopsIt() throws {
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let share = OutgoingShare(partnerLabel: "Sam", ownerName: "Alex", token: ShrInviteFixture.token, key: ShrInviteFixture.key,
                                  createdAt: start)
        #expect(share.invite?.token == ShrInviteFixture.token && share.invite?.name == "Alex")
        let ended = share.ended(now: ShrFixture.now)
        #expect(ended.endedAt == ShrFixture.now && ended.modifiedAt == ShrFixture.now && !ended.isActive && !ended.publishes)
        // Ending twice keeps the first end.
        #expect(ended.ended(now: ShrFixture.now.addingTimeInterval(60)).endedAt == ShrFixture.now)
        // A broken token: no invite.
        var broken = share
        broken.token = "123"
        #expect(broken.invite == nil)
    }

    @Test func incomingShareRoundTripsAndUsesTheToken() throws {
        let invite = ShrInviteFixture.invite(name: "Kim")
        let share = IncomingShare(invite: invite, myName: " Sam ", now: ShrFixture.now)
        #expect(share.id == invite.token && share.settingKey == "share.in.\(invite.token)")
        #expect(share.ownerName == "Kim" && share.myName == "Sam" && share.addedAt == ShrFixture.now && share.isActive && share.invite == invite)
        let again = try #require(IncomingShare(settingValue: share.settingValue))
        #expect(again == share)
        // Token and id from the key.
        let bare = try #require(IncomingShare(settingValue: #"{"ownerName":"Kim","neu":[1]}"#, key: "share.in.\(invite.token)"))
        #expect(bare.id == invite.token && bare.token == invite.token && bare.unknown["neu"] == .array([.number(1)]))
        let removed = share.removed(now: ShrFixture.now.addingTimeInterval(10))
        #expect(!removed.isActive && removed.removedAt == ShrFixture.now.addingTimeInterval(10))
        // Decoded like every record from the settings.
        let settings = [StoredSetting(key: share.settingKey, value: share.settingValue),
                        StoredSetting(key: "share.out.s1", value: #"{"id":"s1","partnerLabel":"Sam"}"#)]
        #expect(SettingRecords.decode(IncomingShare.self, from: settings) == [share])
        #expect(SettingRecords.decode(OutgoingShare.self, from: settings).map(\.id) == ["s1"])
    }
}
