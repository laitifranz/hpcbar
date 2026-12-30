import HPCBarCore
import Testing

/// Reads the state of this Mac's network, whatever it is, and contacts nothing.
@Suite struct ConnectivityTests {
    @Test(.timeLimit(.minutes(1))) func saysAtOnceHowItIsNow() async {
        for _ in 0..<20 {
            var updates = Connectivity.updates().makeAsyncIterator()
            #expect(await updates.next() != nil)
        }
    }
}
