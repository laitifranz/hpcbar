import Foundation
import Testing

@testable import HPCBarCore

@Suite struct FeedClientTests {
    @Test func theUserAgentCarriesTheAppVersion() {
        #expect(FeedClient.userAgent(version: "0.3.0") == "HPCBar/0.3.0")
    }

    @Test func aBuildWithoutAVersionSaysSo() {
        #expect(FeedClient.userAgent(version: nil) == "HPCBar/dev")
        #expect(FeedClient.userAgent(version: " ") == "HPCBar/dev")
    }

    private func response(_ status: Int, headers: [String: String] = [:]) throws -> HTTPURLResponse {
        let url = try #require(URL(string: "https://status.example.org/feed"))
        return try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/2", headerFields: headers))
    }

    @Test func aGoodAnswerIsNoFailure() throws {
        #expect(FeedClient.failure(in: try response(200)) == nil)
        #expect(FeedClient.failure(in: try response(204, headers: ["Server": "cloudflare"])) == nil)
    }

    @Test func aBadStatusIsReportedByItsCode() throws {
        #expect(FeedClient.failure(in: try response(403)) == FeedError(message: "HTTP 403"))
        #expect(FeedClient.failure(in: try response(500)) == FeedError(message: "HTTP 500"))
        // Cloudflare in front of a site that itself says no is still the site saying no.
        #expect(
            FeedClient.failure(in: try response(403, headers: ["Server": "cloudflare"]))
                == FeedError(message: "HTTP 403"))
    }

    @Test func aBotChallengeIsNamed() throws {
        let blocked = FeedError(message: "Blocked by the site’s bot protection")
        #expect(FeedClient.failure(in: try response(403, headers: ["cf-mitigated": "challenge"])) == blocked)
        #expect(FeedClient.failure(in: try response(503, headers: ["CF-Mitigated": "Challenge"])) == blocked)
    }

    @Test(arguments: [
        URLError.Code.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed, .timedOut,
    ])
    func havingNoNetworkIsNotTheFeedFailing(code: URLError.Code) {
        #expect(FeedClient.isConnectivityFailure(URLError(code)))
    }

    @Test func aSiteAnsweringBadlyIsTheFeedFailing() {
        #expect(!FeedClient.isConnectivityFailure(URLError(.badServerResponse)))
        #expect(!FeedClient.isConnectivityFailure(URLError(.cannotConnectToHost)))
        #expect(!FeedClient.isConnectivityFailure(URLError(.secureConnectionFailed)))
        #expect(!FeedClient.isConnectivityFailure(FeedError(message: "HTTP 500")))
    }
}
