import Foundation
@testable import SocialCore
import Testing

struct MastodonMappingTests {
    let page: TimelinePage
    init() throws { page = try MastodonMapping(host: "social.example").timeline(from: fixture("mastodon-home"), nextCursor: "99") }

    @Test func brokenPostCostsOnlyItself() {
        #expect(page.entries.count == 5)
        #expect(page.unreadable == 1)
        #expect(page.nextCursor == "99")
    }

    @Test func keepsServerOrder() {
        #expect(page.entries.map(\.date) == ["2026-01-02T10:00:00Z", "2026-01-02T09:00:00Z", "2026-01-02T11:30:00Z", "2026-01-02T08:00:00Z", "2026-01-02T07:00:00Z"].map(time))
    }

    @Test func readsTextLinksAndMedia() {
        let post = page.entries[0].post
        #expect(post.text.plain == "Hello & welcome\nline two\n\nsite.example/a/long…")
        #expect(Set(post.text.runs.compactMap(\.link?.absoluteString)) == ["https://site.example/a/long/path?x=1&y=2"])
        #expect(post.media.map(\.kind) == [.image, .animation])
        #expect(post.media[0].altText == "A red boat")
        #expect(post.media[0].aspectRatio == 2)
        #expect(post.media[1].aspectRatio == nil)
        #expect(post.card?.title == "Site")
        #expect(post.counts == Counts(replies: 1, reposts: 2, likes: 3))
        #expect(post.author.handle == "alice@social.example")
        #expect(post.unsupported.isEmpty)
    }

    @Test func shareUsesTimeOfSharingAndNamesSharer() {
        let entry = page.entries[1]
        #expect(entry.date == time("2026-01-02T09:00:00Z"))
        #expect(entry.repostedBy?.name == "Alice Example")
        #expect(entry.post.id == "https://other.example/notes/90")
        #expect(entry.id != entry.post.id)
        #expect(entry.post.reference == .mastodon(id: "90"))
        #expect(entry.post.createdAt == time("2026-01-01T08:00:00Z"))
        #expect(entry.post.viewer.isLiked)
        #expect(entry.post.author.name == "bob")
        #expect(entry.post.author.handle == "bob@other.example")
    }

    @Test func warningVisibilityAndPoll() {
        let post = page.entries[2].post
        #expect(post.contentWarning == "Spoiler")
        #expect(post.isSensitive)
        #expect(post.visibility == .followers)
        #expect(post.isReply)
        #expect(post.unsupported == [.poll], "an unreadable poll is announced")
    }

    @Test func quoteReplacesItsFallbackLine() {
        let post = page.entries[3].post
        #expect(post.text.plain == "Agreed")
        guard case .post(let quoted) = post.quote else { Issue.record("quote missing"); return }
        #expect(quoted.text.plain == "Original")
    }

    @Test func withdrawnQuoteAndUnknownVisibility() {
        let post = page.entries[4].post
        #expect(post.quote == .unavailable)
        #expect(post.visibility == .mentioned, "unknown must count as least public")
    }

    @Test func pixelfedShareWithoutMetaAndNewerFields() throws {
        let page = try MastodonMapping(host: "photos.example").timeline(from: fixture("pixelfed-home"))
        #expect(page.unreadable == 0)
        let entry = try #require(page.entries.first)
        #expect(entry.repostedBy?.handle == "dave@photos.example")
        #expect(entry.date == time("2026-01-03T12:00:00Z"))
        #expect(entry.post.text.plain == "A pier")
        #expect(entry.post.media.count == 1)
        #expect(entry.post.quote == nil)
    }

    @Test func samePostViaTwoServersHasSameID() throws {
        // Another server uses another number and server name for the same post.
        let json = String(decoding: try fixture("mastodon-home"), as: UTF8.self).replacingOccurrences(of: "\"id\": \"105\"", with: "\"id\": \"777\"")
        let other = try MastodonMapping(host: "elsewhere.example").timeline(from: Data(json.utf8))
        #expect(other.entries[0].post.reference != page.entries[0].post.reference)
        #expect(other.entries[0].id == page.entries[0].id)
    }

    @Test func errorAnswerIsNotAnEmptyPage() {
        #expect(throws: DecodingError.self) { try MastodonMapping(host: "x.example").timeline(from: Data(#"{"error":"no"}"#.utf8)) }
    }
}
