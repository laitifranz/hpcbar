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
}
