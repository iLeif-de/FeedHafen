import Foundation
@testable import SocialCore
import Testing

struct ATProtoMappingTests {
    let page: TimelinePage
    init() throws { page = try ATProtoMapping().timeline(from: fixture("atproto-home")) }

    @Test func brokenPostCostsOnlyItself() {
        #expect(page.entries.count == 8)
        #expect(page.unreadable == 1)
        #expect(page.nextCursor == "next-1")
    }

    @Test func marksLinksByByteAndSkipsBrokenOnes() {
        let text = page.entries[0].post.text
        #expect(text.plain == "Grüße 👋 @erin.example see site.example #Köln")
        #expect(text.links == [
            "@erin.example → https://bsky.app/profile/did:plc:erin",
            "site.example → https://site.example/",
            "#Köln → https://bsky.app/hashtag/K%C3%B6ln",
        ])
    }

    @Test func readsImagesAndOwnReaction() {
        let post = page.entries[0].post
        #expect(post.media.map(\.altText) == ["A hill", nil])
        #expect(post.media[0].aspectRatio == 1.5)
        #expect(post.viewer.isLiked)
        #expect(post.viewer.likeURI == "at://did:plc:me/app.bsky.feed.like/l1")
        #expect(!post.viewer.isReposted)
        #expect(post.reference == .atProto(uri: "at://did:plc:erin/app.bsky.feed.post/p1", cid: "cid-p1"))
        #expect(post.webURL?.absoluteString == "https://bsky.app/profile/did:plc:erin/post/p1")
        #expect(post.visibility == .everyone)
    }

    @Test func shareUsesTimeOfSharingAndNamesSharer() {
        let entry = page.entries[1]
        #expect(entry.date == time("2026-01-02T09:00:00Z"))
        #expect(entry.repostedBy?.name == "Erin")
        #expect(entry.post.author.name == "Frank")
        #expect(entry.id != entry.post.id)
    }

    @Test func futureCreationTimeDoesNotPinThePost() {
        let entry = page.entries[2]
        #expect(entry.date == time("2026-01-02T08:00:00Z"))
        #expect(entry.post.isSensitive)
        #expect(entry.post.isReply)
        #expect(!entry.post.viewer.canReply)
    }

    @Test func mediaTogetherWithQuote() {
        let post = page.entries[3].post
        #expect(post.media.map(\.kind) == [.video])
        guard case .post(let quoted) = post.quote else { Issue.record("quote missing"); return }
        #expect(quoted.text.plain == "Quoted")
        #expect(quoted.media.map(\.altText) == ["Inside quote"])
        #expect(quoted.author.name == "frank.example")
        #expect(post.unsupported.isEmpty)
    }

    @Test func unavailableAndUnknownContentIsKeptVisible() {
        #expect(page.entries[4].post.quote == .unavailable)
        #expect(page.entries[5].post.unsupported == [.embed])
        #expect(page.entries[6].post.unsupported == [.embed])
        #expect(page.entries[5].post.text.plain == "New kind")
    }

    @Test func unreadableCreationTimeFallsBackToArrival() {
        let entry = page.entries[7]
        #expect(entry.post.createdAt == time("2026-01-02T03:00:00Z"))
        #expect(entry.post.card?.title == "Title")
    }

    @Test func survivesStorage() throws {
        let data = try JSONEncoder().encode(page.entries)
        #expect(try JSONDecoder().decode([TimelineEntry].self, from: data) == page.entries)
    }
}
