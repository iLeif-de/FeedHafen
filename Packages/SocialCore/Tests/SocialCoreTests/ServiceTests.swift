import SocialCore
import Testing

struct ServiceTests {
    @Test(arguments: [
        (Service.mastodon, Network.activityPub),
        (.pixelfed, .activityPub),
        (.bluesky, .atProto),
        (.eurosky, .atProto),
    ])
    func eachServiceUsesItsNetwork(service: Service, network: Network) {
        #expect(service.network == network)
    }

    @Test func storedNamesStayStable() {
        #expect(Service.allCases.map(\.rawValue) == ["mastodon", "pixelfed", "bluesky", "eurosky"])
    }
}
