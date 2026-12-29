import Foundation
import Testing
@testable import ThaliaCore

/// Kv14: „Antworten automatisch empfangen“ – the questionnaire link carries the container's web token, the page saves the
/// sealed answers as the share's `fb-<week>` record, and Thalia fetches that slot for link shares too.
@Suite("Kv14 feedback arrives on its own")
struct Kv14FeedbackCloudTests {
    let week = WeekKey(year: 2027, week: 2)
    let token = ShrInviteFixture.token
    let key = ShrInviteFixture.key
    /// A made-up token in the shape of Apple's (64 hex characters).
    let webToken = String(repeating: "0123456789abcdef", count: 4)

    var survey: SharedSurvey {
        SharedSurvey(PlanSurvey(id: PlanSurvey.feedbackID, title: "Rückmeldung", audience: .person, questions: [
            PlanSurvey.Question(id: "zufrieden", text: "Wie zufrieden bist du mit der Woche?", kind: .scale10Reason),
        ]))
    }

    @Test func theLinkCarriesTheTokenAfterTheHash() throws {
        let cloud = try #require(FeedbackLink.CloudDelivery(apiToken: " \(webToken)\n", isProduction: true))
        #expect(cloud.apiToken == webToken)
        let link = FeedbackLink.requestLink(token: token, key: key, week: week, ownerName: "Alex", survey: survey, cloud: cloud)
        #expect(link.contains("&n=Alex&c=\(webToken)&e=p&q="))
        let base = try #require(link.split(separator: "#").first)
        #expect(!base.contains(webToken))
        let request = try #require(FeedbackLink.request(in: link))
        #expect(request.cloud == cloud && request.week == week && request.ownerName == "Alex")
        // Development builds point the page at the development environment.
        let development = try #require(FeedbackLink.CloudDelivery(apiToken: webToken, isProduction: false))
        let devLink = FeedbackLink.requestLink(token: token, key: key, week: week, ownerName: "Alex", survey: survey, cloud: development)
        #expect(devLink.contains("&e=d&") && FeedbackLink.request(in: devLink)?.cloud?.isProduction == false)
    }

    @Test func withoutATokenTheLinkStaysAsBefore() throws {
        let link = FeedbackLink.requestLink(token: token, key: key, week: week, ownerName: "Alex", survey: survey)
        #expect(!link.contains("&c=") && !link.contains("&e="))
        #expect(try #require(FeedbackLink.request(in: link)).cloud == nil)
        // A broken token in a link is ignored, the questions still open.
        let broken = link.replacingOccurrences(of: "&q=", with: "&c=nicht%20gültig&e=p&q=")
        let request = try #require(FeedbackLink.request(in: broken))
        #expect(request.cloud == nil && request.survey.questions.count == 1)
    }

    @Test func onlyPlausibleTokensAreTaken() {
        #expect(FeedbackLink.CloudDelivery(apiToken: webToken, isProduction: true) != nil)
        #expect(FeedbackLink.CloudDelivery(apiToken: "", isProduction: true) == nil)
        #expect(FeedbackLink.CloudDelivery(apiToken: "kurz", isProduction: true) == nil)
        #expect(FeedbackLink.CloudDelivery(apiToken: "0123456789 abcdef0123456789", isProduction: true) == nil)
        #expect(FeedbackLink.CloudDelivery(apiToken: "0123456789abcdef0123456789&e=d", isProduction: true) == nil)
        #expect(FeedbackLink.CloudDelivery(apiToken: String(repeating: "a", count: 129), isProduction: true) == nil)
    }

    @Test func thaliaFetchesFourWeeksForLinkShares() {
        #expect(FeedbackLink.cloudWeeks(currentWeek: week).map(\.string) == ["2027-W02", "2027-W01", "2026-W53", "2026-W52"])
        #expect(FeedbackLink.cloudWeeks(currentWeek: week).allSatisfy { FeedbackLink.accepts(week: $0, today: week.monday) })
    }

    @Test func theTokenIsPrivateLikeTheShares() {
        #expect(SettingKeys.shareWebToken == "share.web.token")
        #expect(SettingKeys.isSharing(SettingKeys.shareWebToken) && !PlanCSV.isBackupSetting(SettingKeys.shareWebToken))
        #expect(!SettingKeys.all.contains { SettingKeys.shareWebToken.hasPrefix($0) })
    }

    /// The page hashes "thalia-share|<token>|fb-<week>" with WebCrypto; this is the text both sides hash.
    @Test func thePageNamesTheRecordLikeThalia() {
        #expect(ShareRecordNaming.input(token: token.uppercased(), slot: .feedback(week)) == "thalia-share|\(token.lowercased())|fb-2027-W02")
    }
}
