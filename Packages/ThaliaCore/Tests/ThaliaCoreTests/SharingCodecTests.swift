import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3: payloads in and out of `CD_value` – a fake cipher (reversed bytes behind a key check) stands in for the
// App's AES-GCM, so round trips, a wrong key, a broken key, another format and a newer version are tested here.

enum ShrCipherError: Error { case badKey, wrongKey, notBase64 }

/// Reversible, not secret: the key's first four bytes, then the bytes reversed, in base64. Opening checks the key.
struct ShrFakeCipher: ShareCipher {
    let hasher = ShrFakeHasher()

    func sha256(_ data: Data) -> Data { hasher.sha256(data) }

    func seal(_ data: Data, key: Data) throws -> String {
        guard key.count == 32 else { throw ShrCipherError.badKey }
        return (Data(key.prefix(4)) + Data(data.reversed())).base64EncodedString()
    }

    func open(_ text: String, key: Data) throws -> Data {
        guard let raw = Data(base64Encoded: text) else { throw ShrCipherError.notBase64 }
        guard raw.count >= 4, Data(raw.prefix(4)) == Data(key.prefix(4)) else { throw ShrCipherError.wrongKey }
        return Data(raw.dropFirst(4).reversed())
    }
}

enum ShrCodecFixture {
    static let codec = ShareCodec(cipher: ShrFakeCipher())
    static let key = ShrInviteFixture.key
    static let otherKey = ShareBase64URL.encode(Data((0..<32).map { UInt8(255 - $0) }))

    static var meta: ShareMeta {
        ShareMeta(ownerName: "Alex", scopeSummary: ["Alle Jahresziele"], survey: SharedSurvey(PlanSurvey.feedback),
                  weeks: [WeekKey(year: 2026, week: 52)], generatedAt: ShrFixture.now)
    }
}

@Suite("Kv12 sharing: payloads and the codec")
struct SharingCodecTests {
    @Test func payloadsRoundTripThroughTheCodec() throws {
        let codec = ShrCodecFixture.codec
        let snapshot = ShrFixture.snapshot(ShareScope(itemNames: true, notes: true))
        let value = try codec.value(snapshot, key: ShrCodecFixture.key)
        #expect(value.hasPrefix("a1:") && ShareCodec.valuePrefix == "a1:" && ShareCodec.fieldKey == "x")
        // Nothing readable in the stored value.
        #expect(!value.contains("Alex") && !value.contains("Bewegung"))
        #expect(try codec.payload(SharedWeekSnapshot.self, from: value, key: ShrCodecFixture.key) == snapshot)
        let meta = ShrCodecFixture.meta
        #expect(try codec.payload(ShareMeta.self, from: try codec.value(meta, key: ShrCodecFixture.key), key: ShrCodecFixture.key) == meta)
        let feedback = ShareFeedback(week: ShrFixture.week, fromName: "Sam", answers: ["positiv": .init(text: "Viel gelacht")], sentAt: ShrFixture.now)
        let sealed = try codec.value(feedback, key: ShrCodecFixture.key)
        #expect(try codec.payload(ShareFeedback.self, from: " \(sealed)\n", key: ShrCodecFixture.key) == feedback)
    }

    @Test func aWrongKeyOrChangedDataIsDamaged() throws {
        let codec = ShrCodecFixture.codec
        let value = try codec.value(ShrCodecFixture.meta, key: ShrCodecFixture.key)
        #expect(throws: ShareError.damaged) { try codec.payload(ShareMeta.self, from: value, key: ShrCodecFixture.otherKey) }
        // Another format, no prefix, not base64, not JSON inside.
        #expect(throws: ShareError.damaged) { try codec.payload(ShareMeta.self, from: "a2:" + value.dropFirst(3), key: ShrCodecFixture.key) }
        #expect(throws: ShareError.damaged) { try codec.payload(ShareMeta.self, from: String(value.dropFirst(3)), key: ShrCodecFixture.key) }
        #expect(throws: ShareError.damaged) { try codec.payload(ShareMeta.self, from: "a1:%%%", key: ShrCodecFixture.key) }
        let garbage = try ShrFakeCipher().seal(Data("nicht json".utf8), key: try ShareCodec.keyData(ShrCodecFixture.key))
        #expect(throws: ShareError.damaged) { try codec.payload(ShareMeta.self, from: "a1:" + garbage, key: ShrCodecFixture.key) }
        // A snapshot record read as feedback has no week: damaged, not a crash.
        let meta = try codec.value(ShrCodecFixture.meta, key: ShrCodecFixture.key)
        #expect(throws: ShareError.damaged) { try codec.payload(ShareFeedback.self, from: meta, key: ShrCodecFixture.key) }
    }

    @Test func aBrokenKeyIsAnInvalidInvite() {
        let codec = ShrCodecFixture.codec
        #expect(throws: ShareError.invalidInvite) { try codec.value(ShrCodecFixture.meta, key: "zu-kurz") }
        #expect(throws: ShareError.invalidInvite) { try codec.payload(ShareMeta.self, from: "a1:AAAA", key: "") }
        #expect(throws: ShareError.invalidInvite) { try ShareCodec.keyData(ShrCodecFixture.key + "A") }
        #expect((try? ShareCodec.keyData(ShrCodecFixture.key))?.count == 32)
    }

    @Test func aNewerVersionNeedsANewerThalia() throws {
        let codec = ShrCodecFixture.codec
        let key = try ShareCodec.keyData(ShrCodecFixture.key)
        for json in [#"{"v":2,"week":"2026-W52"}"#, #"{"v":2,"ownerName":"Alex"}"#, #"{"v":5,"week":"2026-W52","fromName":"Sam"}"#] {
            let value = "a1:" + (try ShrFakeCipher().seal(Data(json.utf8), key: key))
            #expect(throws: ShareError.newerVersion) { try codec.payload(SharedWeekSnapshot.self, from: value, key: ShrCodecFixture.key) }
            #expect(throws: ShareError.newerVersion) { try codec.payload(ShareMeta.self, from: value, key: ShrCodecFixture.key) }
            #expect(throws: ShareError.newerVersion) { try codec.payload(ShareFeedback.self, from: value, key: ShrCodecFixture.key) }
        }
        #expect(ShareError.newerVersion.hint.contains("aktualisieren"))
    }

    @Test func tooLargeIsRefusedBeforeSealing() {
        var meta = ShrCodecFixture.meta
        meta.scopeSummary = Array(repeating: String(repeating: "x", count: 1000), count: 250)
        #expect(throws: ShareError.tooLarge) { try ShrCodecFixture.codec.value(meta, key: ShrCodecFixture.key) }
    }

    @Test func recordNamesComeFromTheCipher() {
        let codec = ShrCodecFixture.codec
        let token = ShrInviteFixture.token
        #expect(codec.recordName(token: token, slot: .meta) == ShareRecordNaming.recordName(token: token, slot: .meta, hasher: ShrFakeHasher()))
        #expect(ShareRecordNaming.isRecordName(codec.recordName(token: token, slot: .week(ShrFixture.week))))
    }

    @Test func metaCarriesTheQuestionnaireAndTheEnd() throws {
        var share = OutgoingShare(partnerLabel: "Sam", ownerName: "Alex", token: ShrInviteFixture.token, key: ShrInviteFixture.key,
                                  scope: ShareScope(allGoals: false, goalKeys: ["1"]), createdAt: ShrFixture.now)
        let weeks = [WeekKey(year: 2026, week: 51), WeekKey(year: 2026, week: 52), WeekKey(year: 2026, week: 51)]
        let meta = ShareMeta.make(share: share, survey: PlanSurvey.feedback, goals: ShrFixture.goals, weeks: weeks, now: ShrFixture.now)
        #expect(meta.ownerName == "Alex" && meta.weeks == [WeekKey(year: 2026, week: 52), WeekKey(year: 2026, week: 51)])
        #expect(meta.scopeSummary.first == "Ziele: Fitness" && meta.scopeSummary.last == ShareTexts.neverShared && !meta.isEnded)
        let survey = try #require(meta.survey)
        #expect(survey.id == "rueckmeldung" && survey.questions.count == 7 && survey.questions[0].kind == .scale10Reason)
        #expect(survey.questions[1].kind == .yesNo && survey.question("positiv")?.kind == .text)
        // The other person's form uses the owner's questions as a questionnaire of a person.
        #expect(survey.planSurvey.audience == .person && survey.planSurvey.questions.map(\.id) == PlanSurvey.feedback.questions.map(\.id))
        #expect(try ShareMeta.decode(try meta.jsonData()) == meta)
        share = share.ended(now: ShrFixture.now)
        #expect(ShareMeta.make(share: share, survey: nil, goals: [], weeks: [], now: ShrFixture.now).isEnded)
        // Missing meta: the share is gone.
        #expect(ShareMeta.isEnded(nil) && !ShareMeta.isEnded(meta))
        // An unknown question kind reads as text and is kept.
        let odd = #"{"v":1,"ownerName":"Alex","survey":{"id":"rueckmeldung","title":"R","questions":[{"id":"a","text":"?","kind":"skala5"},{"text":"ohne id"}]},"weeks":["2026-W52","kaputt"],"neu":true}"#
        let read = try ShareMeta.decode(Data(odd.utf8))
        #expect(read.survey?.questions.count == 1 && read.survey?.questions.first?.kind == .text && read.survey?.questions.first?.kindText == "skala5")
        #expect(read.weeks == [WeekKey(year: 2026, week: 52)] && read.endedAt == nil)
    }
}
