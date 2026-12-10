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
