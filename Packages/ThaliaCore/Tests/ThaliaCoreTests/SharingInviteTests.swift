import Foundation
import Testing
@testable import ThaliaCore

// Kv12 wave 3: the invite link – built and read back, found in pasted text with line breaks and spaces inside, wrong
// lengths and garbage refused; the slots and the record names (with a fake hash). Neutral sample names only.

/// Random numbers that repeat (SplitMix64), so invites in tests are always the same.
struct ShrSeededGenerator: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Not SHA-256: 32 bytes mixed from the input (FNV-1a, four lanes) – enough to test the names' form.
struct ShrFakeHasher: ShareHasher {
    func sha256(_ data: Data) -> Data {
        var bytes: [UInt8] = []
        for lane in 0..<4 {
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325 ^ UInt64(lane)
            for byte in data {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01B3
            }
            for shift in 0..<8 { bytes.append(UInt8((hash >> (UInt64(shift) * 8)) & 0xFF)) }
        }
        return Data(bytes)
    }
}

enum ShrInviteFixture {
    static func invite(name: String = "Alex", seed: UInt64 = 7) -> ShareInvite {
        var generator = ShrSeededGenerator(seed: seed)
        return ShareInvite.make(name: name, using: &generator)
    }

    static let token = "0123456789abcdef0123456789abcdef"
    static let key = ShareBase64URL.encode(Data((0..<32).map { UInt8($0 * 7 % 256) }))
}

@Suite("Kv12 sharing: the invite link")
struct SharingInviteTests {
    @Test func aNewInviteHasTheRightFormAndRoundTrips() throws {
        let invite = ShrInviteFixture.invite()
        #expect(invite.token.count == 32 && invite.token.allSatisfy { $0.isHexDigit && !$0.isUppercase })
        #expect(invite.key.count == 43 && invite.keyData?.count == 32 && !invite.key.contains("=") && !invite.key.contains("+"))
        #expect(invite.link == "thalia://teilen?t=\(invite.token)&k=\(invite.key)&n=Alex")
        #expect(ShareInvite.find(in: invite.link) == invite && ShareInvite.parse(invite.link) == invite)
        let url = try #require(invite.url)
        #expect(ShareInvite(url: url) == invite && ShareInvite.isInviteURL(url))
        // The same seed gives the same invite, another seed another.
        #expect(ShrInviteFixture.invite() == invite && ShrInviteFixture.invite(seed: 8) != invite)
        // The system's random numbers.
        let share = OutgoingShare.make(partnerLabel: "Sam", ownerName: "Alex", scope: ShareScope(), mode: .live)
        #expect(ShareInvite.isToken(share.token) && ShareInvite.isKey(share.key) && share.invite?.name == "Alex")
    }

    @Test func namesArePercentEncodedAndShort() throws {
        let invite = try #require(ShareInvite(token: ShrInviteFixture.token, key: ShrInviteFixture.key, name: "  Kim  Müller & Söhne "))
        #expect(invite.name == "Kim Müller & Söhne")
        #expect(invite.link.hasSuffix("&n=Kim%20M%C3%BCller%20%26%20S%C3%B6hne"))
        #expect(ShareInvite.find(in: invite.link)?.name == "Kim Müller & Söhne")
        let long = try #require(ShareInvite(token: ShrInviteFixture.token, key: ShrInviteFixture.key, name: String(repeating: "Sam", count: 20)))
        #expect(long.name.count == 40)
        // No name: no "&n=", and it reads back empty; a name written with "+" for spaces reads too.
        let bare = try #require(ShareInvite(token: ShrInviteFixture.token, key: ShrInviteFixture.key))
        #expect(!bare.link.contains("&n=") && ShareInvite.find(in: bare.link)?.name == "")
        #expect(ShareInvite.find(in: bare.link + "&n=Sam+K.")?.name == "Sam K")
        #expect(ShareInvite.cleanName("Alex\u{0007}\nB") == "Alex B")
        #expect(ShareTexts.inviteTitle("") == "Jemand möchte Ziele mit dir teilen" && ShareTexts.inviteTitle("Kim") == "Kim möchte Ziele mit dir teilen")
    }

    @Test func foundInsidePastedText() throws {
        let invite = ShrInviteFixture.invite(name: "Alex B")
        let message = "Hallo! Öffne den Link auf einem Gerät mit Thalia:\n\(invite.link)\nBis bald."
        #expect(ShareInvite.find(in: message) == invite)
        // Right before a word or punctuation.
        #expect(ShareInvite.find(in: "Link: \(invite.link). Danke!")?.name == "Alex B")
        #expect(ShareInvite.find(in: "(\(invite.link))")?.token == invite.token)
        // Upper case scheme and token.
        let shouted = invite.link.replacingOccurrences(of: "thalia://teilen", with: "THALIA://Teilen")
            .replacingOccurrences(of: invite.token, with: invite.token.uppercased())
        #expect(ShareInvite.find(in: shouted) == invite)
    }

    @Test func lineBreaksAndSpacesInsideTheLinkAreFine() throws {
        let invite = ShrInviteFixture.invite(name: "Sam")
        let token = invite.token
        let key = invite.key
        let broken = "thalia://tei\nlen?t=\(token.prefix(10))\n\(token.dropFirst(10)) &k=\(key.prefix(20))\r\n  \(key.dropFirst(20))&n=Sam"
        #expect(ShareInvite.find(in: "Schau mal: " + broken + " ok?") == invite)
        // Spaces around the separators and a "/" before "?".
        let spaced = "thalia://teilen/ ? t = \(token) & k = \(key) & n = Sam"
        #expect(ShareInvite.find(in: spaced) == invite)
        // A break inside a percent escape of the name.
        let named = try #require(ShareInvite(token: token, key: key, name: "Kim Ö"))
        let split = named.link.replacingOccurrences(of: "%C3%96", with: "%C\n3%96")
        #expect(ShareInvite.find(in: split)?.name == "Kim Ö")
    }

    @Test func parametersInAnyOrderAndUnknownOnesSkipped() {
        let invite = ShrInviteFixture.invite(name: "Kim")
        let text = "thalia://teilen?x=1&n=Kim&k=\(invite.key)&utm=abc&t=\(invite.token)"
        #expect(ShareInvite.find(in: text) == invite)
    }

    @Test func wrongLengthsAndGarbageAreRefused() {
        let invite = ShrInviteFixture.invite()
        let token = invite.token
        let key = invite.key
        let refused = [
            "", "Hallo", "thalia://teilen", "thalia://teilen?", "thalia://teilen?t=xyz&k=abc",
            "thalia://teilen?t=\(token.dropLast())&k=\(key)",
            "thalia://teilen?t=\(token)0&k=\(key)",
            "thalia://teilen?t=\(token)&k=\(key.dropLast())",
            "thalia://teilen?t=\(token)&k=\(key)A",
            "thalia://teilen?t=\(token.dropLast())g&k=\(key)",
            "thalia://teilen?k=\(key)",
            "thalia://teilen?t=\(token)",
            "thalia://today?t=\(token)&k=\(key)",
            "https://teilen?t=\(token)&k=\(key)",
            "thalia://teilen?t=\(token)&k=\(key.dropLast(2))+/",
        ]
        for text in refused { #expect(ShareInvite.find(in: text) == nil, "\(text)") }
        #expect(ShareInvite(token: "abc", key: key) == nil && ShareInvite(token: token, key: "abc") == nil)
        // A broken link first, a good one later in the text: the good one.
        let both = "Alt: thalia://teilen?t=\(token.dropLast(3))&k=\(key)\nNeu: \(invite.link)"
        #expect(ShareInvite.find(in: both) == invite)
    }

    @Test func inviteURLsAreRecognisedBeforeOtherRoutes() throws {
        #expect(ShareInvite.isInviteURL(try #require(URL(string: "thalia://teilen?t=1"))))
        #expect(ShareInvite.isInviteURL(try #require(URL(string: "THALIA://TEILEN"))))
        #expect(ShareInvite.isInviteURL(try #require(URL(string: "thalia:teilen?t=1"))))
        #expect(!ShareInvite.isInviteURL(try #require(URL(string: "thalia://today"))))
        #expect(!ShareInvite.isInviteURL(try #require(URL(string: "https://teilen.example/?t=1"))))
        #expect(!ShareInvite.isInviteURL(try #require(URL(string: "thalia:teilenx?t=1"))))
    }

    @Test func everyInviteURLThatIsRecognisedIsRead() throws {
        let invite = ShrInviteFixture.invite(name: "Sam")
        // Without the slashes ("thalia:teilen?…"), with one, any case: recognised as an invite and read as one.
        let forms = [invite.link, invite.link.replacingOccurrences(of: "thalia://", with: "thalia:"),
                     invite.link.replacingOccurrences(of: "thalia://", with: "THALIA:"),
                     invite.link.replacingOccurrences(of: "thalia://teilen", with: "thalia:teilen/")]
        for form in forms {
            let url = try #require(URL(string: form), "\(form)")
            #expect(ShareInvite.isInviteURL(url) && ShareInvite(url: url) == invite, "\(form)")
            #expect(ShareInvite.find(in: "Hier: \(form) bis dann") == invite, "\(form)")
        }
        #expect(ShareInvite.find(in: invite.link.replacingOccurrences(of: "thalia://", with: "thalia:/")) == invite)
        // Three slashes, or another word after "thalia:": not an invite.
        #expect(ShareInvite.find(in: invite.link.replacingOccurrences(of: "thalia://", with: "thalia:///")) == nil)
        #expect(ShareInvite.find(in: invite.link.replacingOccurrences(of: "thalia://teilen", with: "thalia:heute")) == nil)
    }

    @Test func hostileTextReturnsQuickly() {
        let invite = ShrInviteFixture.invite(name: "Kim")
        let clock = ContinuousClock()
        let hostile = [
            String(repeating: "thalia://teilen?x=", count: 12_000),
            String(repeating: "thalia://teilen?a=thalia://teilen?a=&", count: 6_000),
            String(repeating: "thalia://teilen?n=" + String(repeating: "a", count: 500), count: 400),
            "thalia://teilen?" + String(repeating: " ", count: 200_000) + "t=\(invite.token)&k=\(invite.key)",
            String(repeating: "t h a l i a : / / t e i l e n ? t = ", count: 6_000),
        ]
        for text in hostile {
            let elapsed = clock.measure { #expect(ShareInvite.find(in: text) == nil) }
            #expect(elapsed < .seconds(3), "\(text.prefix(30)) took \(elapsed)")
        }
        // A real invite after a long text is still found; one beyond the first 64 K characters isn't looked for.
        #expect(ShareInvite.find(in: String(repeating: "Hallo ", count: 5_000) + invite.link) == invite)
        #expect(ShareInvite.find(in: String(repeating: "x", count: ShareInvite.scanLimit) + " " + invite.link) == nil)
    }

    @Test func base64URLRoundTrips() {
        let data = Data([0xFB, 0xFF, 0xBF, 0x00, 0x10, 0x3E, 0x3F])
        let text = ShareBase64URL.encode(data)
        #expect(text == "-_-_ABA-Pw" && ShareBase64URL.decode(text) == data)
        #expect(ShareBase64URL.decode("ab+c") == nil && ShareBase64URL.decode("a") == nil && ShareBase64URL.decode("ab=") == nil)
    }

    @Test func slotsReadBack() {
        let week = WeekKey(year: 2026, week: 52)
        let slots: [ShareSlot] = [.now, .week(week), .feedback(week), .meta]
        #expect(slots.map(\.string) == ["now", "week-2026-W52", "fb-2026-W52", "meta"])
        for slot in slots { #expect(ShareSlot(slot.string) == slot) }
        #expect(ShareSlot.week(week).week == week && ShareSlot.now.week == nil)
        for text in ["", "Now", "week-", "week-2026-52", "fb-KW52 2026", "week-2026-W60", "meta2"] { #expect(ShareSlot(text) == nil, "\(text)") }
    }

    @Test func recordNamesAreDerivedAndSayNothing() {
        let hasher = ShrFakeHasher()
        let token = ShrInviteFixture.token
        let week = WeekKey(year: 2027, week: 1)
        #expect(ShareRecordNaming.input(token: token, slot: .now) == "thalia-share|\(token)|now")
        #expect(ShareRecordNaming.input(token: token.uppercased(), slot: .feedback(week)) == "thalia-share|\(token)|fb-2027-W01")
        let names = [ShareSlot.now, .meta, .week(week), .feedback(week)].map { ShareRecordNaming.recordName(token: token, slot: $0, hasher: hasher) }
        #expect(Set(names).count == 4)
        for name in names {
            #expect(name.count == 42 && ShareRecordNaming.isRecordName(name) && !name.contains(token) && !name.contains("2027"), "\(name)")
        }
        // The same token and slot always give the same name; another token another.
        #expect(ShareRecordNaming.recordName(token: token, slot: .now, hasher: hasher) == names[0])
        #expect(ShareRecordNaming.recordName(token: String(token.reversed()), slot: .now, hasher: hasher) != names[0])
        #expect(ShareRecordNaming.hex(Data([0, 15, 255])) == "000fff")
        #expect(!ShareRecordNaming.isRecordName("t-ABC") && !ShareRecordNaming.isRecordName("x-" + String(repeating: "a", count: 40)))
    }
}
