import SocialCore
import SwiftUI

/// One post in the stream or in a conversation (A3).
struct PostView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Detail.self) private var detail
    @Environment(Composer.self) private var composer
    @Environment(Reactions.self) private var reactions
    @Environment(\.openURL) private var openURL
    let post: Post
    var sharer: Author?
    /// When it was shared; without it the time of writing is shown.
    var shareDate: Date?
    /// The accounts through which it arrived; reactions go out through them (A5).
    let copies: [StreamItem.Copy]
    var showsOrigin = true
    /// Selecting text would swallow the click that opens the conversation.
    var canSelectText = false
    /// Opening a person from the stream starts the right column over.
    var isInStream = false
    /// Off where the surrounding row brings a menu of its own.
    var hasMenu = true
    /// Off where the place already says that it answers something.
    var marksReply = true
    @State private var isRevealed = false
    @State private var madeCard: LinkCard?
    @State private var isTranslating = false

    var body: some View {
        if hasMenu && !selectionNeedsPress { whole.contentShape(.rect).contextMenu { commands }.translates(post.translatable, isPresented: $isTranslating) } else { whole.translates(post.translatable, isPresented: $isTranslating) }
    }

    /// With a finger, selecting and the menu both start with a long press. The “…” button offers the same commands.
    private var selectionNeedsPress: Bool {
        #if os(iOS)
        canSelectText
        #else
        false
        #endif
    }

    private var commands: PostCommands { PostCommands(post: post, copies: copies, isInStream: isInStream) { isTranslating = true } }

    private func commands(_ person: Author) -> PersonCommands { PersonCommands(person: person, accountIDs: copies.map(\.accountID), isInStream: isInStream) }

    private var whole: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { open(post.author) } label: { AvatarView(url: post.author.avatarURL, size: 40) }
                .buttonStyle(.plain).contextMenu { commands(post.author) }.accessibilityHidden(true) // the name does the same
            VStack(alignment: .leading, spacing: 6) {
                if let sharer {
                    Button { open(sharer) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.2.squarepath").foregroundStyle(.green)
                            AvatarView(url: sharer.avatarURL, size: 20)
                            Text("\(sharer.name) shared").fontWeight(.medium).lineLimit(1)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(Text(verbatim: "@\(sharer.handle)")).contextMenu { commands(sharer) }
                    .keyPart(.sharer, says: { .person(sharer) }) { open(sharer) }
                }
                if marksReply, post.isReply {
                    Label("A reply", systemImage: "arrow.turn.down.right").labelStyle(.titleAndIcon).scaledFont(.small).foregroundStyle(.secondary)
                }
                header
                if post.isPrivate { PrivateLabel() }
                if let warning = post.contentWarning {
                    HStack {
                        Label { Text(verbatim: warning) } icon: { Image(systemName: "exclamationmark.triangle") }
                        Spacer()
                        Button { isRevealed.toggle() } label: { isRevealed ? Text("Hide") : Text("Show") }
                            .keyPart(.warning, says: { [.init(warning, language: SpokenLanguage.detect(warning, stated: nil))] }) { isRevealed.toggle() }
                    }
                    .padding(8).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                }
                if post.contentWarning == nil || isRevealed { content }
                footer
            }
            .opens(.warning(post.id), isRevealed)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func open(_ author: Author) { detail.openProfile(author, through: copies.map(\.accountID), startsOver: isInStream) }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Button { open(post.author) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: post.author.name).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                    Text(verbatim: "@\(post.author.handle)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).help("Show Profile").contextMenu { commands(post.author) }
            .keyPart(.author, says: { .person(post.author) }) { open(post.author) }
            Spacer(minLength: 4)
            TimeText(date: shareDate ?? post.createdAt)
        }
    }

    /// From the service, or made by the app where the account's server makes none (D-030).
    private var card: LinkCard? { post.card ?? copies.lazy.compactMap(\.post.card).first ?? madeCard ?? receiver.flatMap { accounts.cards.known(post, $0) } }

    private var receiver: Account? { copies.first.flatMap { copy in accounts.accounts.first { $0.id == copy.accountID } } }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) { parts }
            .task(id: post.text) {
                madeCard = nil // the post may have been edited
                guard card == nil, let receiver else { return }
                madeCard = await accounts.cards.card(for: post, receiver, accounts.session(for: receiver))
            }
    }

    @ViewBuilder private var parts: some View {
        let card = card, text = post.shownText(above: card)
        if !text.characters.isEmpty {
            LinkedText(text: text, isOpened: canSelectText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opensHashtags(of: text, through: copies.map(\.accountID), startsOver: isInStream)
        }
        if !post.media.isEmpty {
            // Opening the warning also shows the media.
            MediaGrid(media: post.media, postID: post.id, hasWarning: post.isSensitive && post.contentWarning == nil, isCovered: accounts.coversMedia(of: post, for: copies.map(\.accountID)), original: post.webURL)
        }
        if let poll = post.poll, let copy = copies.first { PollView(poll: poll, copy: copy, original: post.webURL) }
        if let quote = post.quote { QuoteView(quote: quote, copies: copies, isInStream: isInStream) }
        if let card { CardView(card: card).contextMenu { CardCommands(card: card) }.keyPart(.card, says: { card.spoken(.app, stated: nil) }) { openURL(card.url) } }
        if !post.unsupported.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                post.unsupported == [.poll] ? Text("This post contains a poll.") : Text("This post contains something FeedHafen cannot show.")
                if let url = post.webURL { Link("Open Original", destination: url).keyPart(.original, says: { .label("Open Original") }) { openURL(url) } }
            }
            .scaledFont(.callout).foregroundStyle(.secondary)
        }
    }

    #if os(macOS)
    private static let footerSize = TextRole.small, footerSpacing = 14.0
    #else
    /// The areas for the finger already keep the symbols apart.
    private static let footerSize = TextRole.callout, footerSpacing = 5.0
    #endif

    private var footer: some View {
        HStack(spacing: Self.footerSpacing) {
            Button { composer.reply(to: copies) } label: {
                Label { Text(post.counts.replies, format: .number.notation(.compactName)) } icon: { Image(systemName: "bubble.left") }
                    .labelStyle(.titleAndIcon).lineLimit(1).fixedSize().tapArea()
            }
            .buttonStyle(.plain).disabled(!composer.canReply(copies)).help("Reply")
            .accessibilityLabel("Reply").accessibilityValue(Text("\(post.counts.replies) replies"))
            ReactionButton(reaction: .repost, count: post.counts.reposts, copies: copies, isInStream: isInStream)
            ReactionButton(reaction: .like, count: post.counts.likes, copies: copies, isInStream: isInStream)
            // Nobody else could open the link to a private mention.
            if let url = post.webURL, !post.isPrivate {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up").padding(.horizontal, 2).tapArea() }
                    .buttonStyle(.plain).help("Share with App…").accessibilityLabel("Share with App…")
            }
            Menu { commands } label: { Image(systemName: "ellipsis").padding(.horizontal, 2).tapArea() }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("More").accessibilityLabel("More")
            Spacer(minLength: 4)
            if showsOrigin {
                // Only the server where it was written has shown it so far (A31).
                if !copies.isEmpty, copies.allSatisfy({ $0.post.reference == .remote }), let host = URL(string: post.id)?.host() {
                    Text(verbatim: host).lineLimit(1).truncationMode(.middle).scaledFont(.small)
                } else {
                    OriginLabel(accounts: copies.compactMap { copy in accounts.accounts.first { $0.id == copy.accountID } })
                }
            }
        }
        .scaledFont(Self.footerSize).foregroundStyle(.secondary)
    }
}

/// Marks what only the people mentioned can see (A3).
struct PrivateLabel: View {
    var body: some View {
        Label { Text("Private mention") } icon: { Image(systemName: "lock.fill") }
            .scaledFont(.callout, .medium).foregroundStyle(.purple)
            .help("Only the people mentioned can see this post.")
    }
}

/// Through which accounts something arrived; shorter where there is little room (A3).
struct OriginLabel: View {
    @Environment(AccountStore.self) private var store
    let accounts: [Account]

    var body: some View {
        let full = Text("via \(list { "\($0.service.name) (\($0.handle))" })")
        let short = Text(verbatim: list { $0.shortLabel(among: store.accounts) })
        Group {
            #if os(macOS)
            ViewThatFits(in: .horizontal) { full; short }
            #else
            short
            #endif
        }
        .lineLimit(1).truncationMode(.middle).scaledFont(.small)
        .help(full)
        .accessibilityLabel(full)
    }

    private func list(_ name: (Account) -> String) -> String { accounts.map(name).formatted(.list(type: .and, width: .narrow)) }
}

/// Ways to share with own words or through another account (A5, A14).
struct ShareOptions: View {
    @Environment(Composer.self) private var composer
    let copies: [StreamItem.Copy]

    var body: some View {
        Button("Quote…", systemImage: "quote.bubble") { composer.quote(copies) }.menuKey(.quote).disabled(!composer.canQuote(copies))
        if let post = copies.first?.post {
            let targets = composer.forwardChoices(post)
            if !targets.isEmpty {
                Menu("Pass On To…", systemImage: "arrowshape.turn.up.right") {
                    ForEach(targets) { account in
                        Button { composer.forward(post, to: account) } label: { Text(verbatim: "\(account.service.name) · @\(account.handle)") }
                    }
                }
            }
        }
    }
}

/// Shares or likes. A click acts at once; the context menu offers other accounts and the list of people (A5, A9).
private struct ReactionButton: View {
    @Environment(Reactions.self) private var reactions
    @Environment(Detail.self) private var detail
    let reaction: Reaction
    let count: Int
    let copies: [StreamItem.Copy]
    let isInStream: Bool

    private var isOn: Bool { copies.contains { $0.post.has(reaction) } }

    var body: some View {
        let standard = reactions.standard(reaction, copies)
        // Not disabled as a whole: the menu must stay reachable.
        let isBlocked = standard.map { !reactions.canReact(reaction, to: $0) } ?? true
        Button {
            if let standard, !isBlocked { Task { await reactions.toggle(reaction, on: standard) } }
        } label: { label.opacity(isBlocked ? 0.5 : 1) }
            .buttonStyle(.plain)
            .contextMenu { menu }
            .help(Text("\(title) – right-click for more"))
            .accessibilityLabel(title)
            .accessibilityValue(reaction == .like ? Text("\(count) likes") : Text("\(count) shares"))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private var menu: some View {
        Section(reaction == .like ? "Favorite as…" : "Share as…") {
            ForEach(reactions.choices(for: copies)) { account in
                Toggle(isOn: Binding { reactions.has(reaction, copies, as: account) } set: { _ in
                    Task { await reactions.toggle(reaction, on: copies, as: account) }
                }) { Text(verbatim: "@\(account.handle)") }
                    .disabled(!reactions.canReact(reaction, to: copies, as: account))
            }
        }
        if reaction == .repost {
            ShareOptions(copies: copies)
            Divider()
        }
        // The section already draws a line below itself.
        Button(reaction == .like ? "Show Who Favorited" : "Show Who Shared") {
            guard let post = copies.first?.post else { return }
            detail.openPeople(reaction == .like ? .likes(post) : .reposts(post), through: copies.map(\.accountID), startsOver: isInStream)
        }
    }

    private var title: Text {
        switch reaction {
        case .like: isOn ? Text("Remove from favorites") : Text("Favorite")
        case .repost: isOn ? Text("Stop sharing") : Text("Share")
        }
    }

    private var label: some View {
        Label { Text(count, format: .number.notation(.compactName)) } icon: {
            Image(systemName: reaction == .like ? (isOn ? "star.fill" : "star") : "arrow.2.squarepath")
        }
        .labelStyle(.titleAndIcon).lineLimit(1).fixedSize()
        .fontWeight(isOn ? .bold : .regular)
        .foregroundStyle(isOn ? (reaction == .like ? Color.orange : Color.green) : Color.secondary)
        .tapArea()
    }
}

struct TimeText: View {
    let date: Date
    var body: some View {
        Text(date, format: Calendar.current.isDateInToday(date) ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated).hour().minute())
            .scaledFont(.callout).foregroundStyle(.secondary).fixedSize()
            .help(Text(date, format: .dateTime.day().month(.wide).year().hour().minute()))
    }
}

struct AvatarView: View {
    let url: URL?
    let size: CGFloat
    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: {
            Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.tertiary)
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

private struct MediaGrid: View {
    @AppStorage(ReadingChoice.mediaCover) private var cover = MediaCover.account
    let media: [Media]
    let postID: String
    /// They carry a content warning that is not written out above.
    let hasWarning: Bool
    /// What the receiving accounts want.
    let isCovered: Bool
    let original: URL?
    @State private var isRevealed = false
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #else
    @State private var show: PictureShow?
    #endif

    private var isHidden: Bool { hasWarning && !isRevealed && (cover == .always || cover == .account && isCovered) }

    var body: some View { grid.opens(.media(postID), !isHidden) }

    @ViewBuilder private var grid: some View {
        if isHidden {
            HStack {
                Label("Sensitive media", systemImage: "eye.slash")
                Spacer()
                Button("Show") { isRevealed = true }.keyPart(.sensitive, says: { .label("Sensitive media") }) { isRevealed = true }
            }
            .padding(8).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        } else {
            PictureRows(ratios: media.map(\.aspectRatio)) {
                ForEach(Array(media.enumerated()), id: \.offset) { index, item in MediaTile(item: item, original: original) { open(index) }.keyPart(.media(index), says: { item.spoken(.app, stated: nil) }) { open(index) } }
            }
            #if os(iOS)
            .fullScreenCover(item: $show) { PictureViewer(show: $0) }
            #endif
        }
    }

    private func open(_ index: Int) {
        let chosen = PictureShow(media: media, start: index, original: original)
        #if os(macOS)
        openWindow(id: PictureViewer.windowID, value: chosen)
        #else
        show = chosen
        #endif
    }
}

private struct MediaTile: View {
    let item: Media
    let original: URL?
    let open: () -> Void
    @State private var isShowingText = false

    var body: some View {
        Button(action: open) {
            // The empty base takes the size from the layout. If the shape was unknown, the picture gets a margin rather than being cropped.
            Color.secondary.opacity(0.12)
                .overlay {
                    AsyncImage(url: item.previewURL ?? (item.kind == .image ? item.url : nil)) { $0.resizable().scaledToFit() } placeholder: { symbol }
                        .allowsHitTesting(false)
                }
                .overlay { if item.kind != .image { Image(systemName: item.kind == .audio ? "waveform" : "play.circle.fill").font(.largeTitle).foregroundStyle(.white).shadow(radius: 3) } }
                .clipShape(.rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { PictureCommands(item: item, original: original) }
        .accessibilityLabel(label)
        .overlay(alignment: .bottomLeading) {
            if let text = item.altText {
                Button { isShowingText = true } label: { Text(verbatim: "ALT").scaledFont(.small, .bold) }
                    .buttonStyle(.borderedProminent).tint(.black.opacity(0.7)).controlSize(.small)
                    .padding(6)
                    .help("Show Image Description")
                    .accessibilityHidden(true) // VoiceOver reads the text on the image itself
                    .popover(isPresented: $isShowingText) {
                        ScrollView { Text(verbatim: text).textSelection(.enabled).padding().frame(width: 300, alignment: .leading) }
                            .frame(maxHeight: 300)
                    }
            }
        }
    }

    private var symbol: some View { Image(systemName: "photo").foregroundStyle(.tertiary) }

    private var label: Text {
        if let text = item.altText { return Text(verbatim: text) }
        return switch item.kind {
        case .video, .animation: Text("Video")
        case .audio: Text("Audio")
        case .image, .unknown: Text("Image without description")
        }
    }
}

struct CardView: View {
    let card: LinkCard
    /// Already loaded picture, for drafts.
    var picture: CGImage?
    /// Leaves room for a button in the upper corner.
    var hasButton = false
    var body: some View {
        Link(destination: card.url) {
            HStack(spacing: 10) {
                if let picture {
                    Color.clear.frame(width: 72, height: 72).overlay { Image(decorative: picture, scale: 1).resizable().scaledToFill() }.clipped()
                } else if let image = card.imageURL {
                    Color.secondary.opacity(0.12).frame(width: 72, height: 72)
                        .overlay { AsyncImage(url: image) { $0.resizable().scaledToFill() } placeholder: { Color.clear } }
                        .clipped()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: card.title.isEmpty ? card.url.absoluteString : card.title).fontWeight(.medium).lineLimit(2)
                    if !card.summary.isEmpty { Text(verbatim: card.summary).scaledFont(.callout).foregroundStyle(.secondary).lineLimit(2) }
                    Text(verbatim: card.url.host() ?? "").scaledFont(.small).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.vertical, 6).padding(.trailing, hasButton ? 34 : 8).padding(.leading, card.imageURL == nil && picture == nil ? 10 : 0)
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.primary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
    }
}

/// Answers to choose from, afterward the result (A3, A5).
private struct PollView: View {
    @Environment(Reactions.self) private var reactions
    let poll: Poll
    let copy: StreamItem.Copy
    let original: URL?
    @State private var chosen: Set<Int> = []
    @State private var isSending = false

    var body: some View {
        let showsResult = poll.hasVoted || poll.isOver
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(poll.options.enumerated()), id: \.offset) { index, option in
                if showsResult { result(index, option) } else { choice(index, option) }
            }
            // Below each other when large text leaves no room for one line.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { voteButton(showsResult); numbers.lineLimit(1) }
                VStack(alignment: .leading, spacing: 6) { voteButton(showsResult); numbers }
            }
            .scaledFont(.callout).foregroundStyle(.secondary)
        }
        .padding(10)
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
    }

    @ViewBuilder private func voteButton(_ showsResult: Bool) -> some View {
        if !showsResult {
            Button("Vote") {
                isSending = true
                Task { await reactions.vote(chosen, on: copy); isSending = false }
            }
            .disabled(chosen.isEmpty || isSending || !reactions.canVote(on: copy))
        }
    }

    @ViewBuilder private var numbers: some View {
        Text("\(poll.participants) participants")
        if poll.isOver { Text("Ended") } else if let end = poll.endsAt { Text("Ends \(end, format: .relative(presentation: .named))") }
    }

    private func choice(_ index: Int, _ option: Poll.Option) -> some View {
        Button {
            if chosen.contains(index) { chosen.remove(index) } else if poll.allowsSeveral { chosen.insert(index) } else { chosen = [index] }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: poll.allowsSeveral ? (chosen.contains(index) ? "checkmark.square.fill" : "square") : (chosen.contains(index) ? "largecircle.fill.circle" : "circle"))
                    .foregroundStyle(chosen.contains(index) ? Color.accentColor : .secondary)
                Text(verbatim: option.title).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(8).background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 6)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen.contains(index) ? .isSelected : [])
    }

    private func result(_ index: Int, _ option: Poll.Option) -> some View {
        let share = poll.share(index)
        return HStack(spacing: 8) {
            Text(verbatim: option.title).fontWeight(poll.ownVotes.contains(index) ? .semibold : .regular)
            if poll.ownVotes.contains(index) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor).accessibilityLabel("Your vote") }
            Spacer(minLength: 4)
            if let share { Text(share, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary) }
        }
        .padding(8)
        .background(alignment: .leading) {
            GeometryReader { area in
                RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.4))
                RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.22)).frame(width: area.size.width * (share ?? 0))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct QuoteView: View {
    @Environment(Detail.self) private var detail
    @Environment(AccountStore.self) private var accounts
    @Environment(Speaker.self) private var speaker: Speaker?
    let quote: Quote
    /// The post around it, as each receiving account knows it; none in a draft.
    var copies: [StreamItem.Copy] = []
    var isInStream = false
    @State private var isRevealed = false
    @State private var isTranslating = false

    private var accountIDs: [Account.ID] { copies.map(\.accountID) }

    var body: some View {
        if case .post(let post) = quote, !copies.isEmpty {
            // Tab stops at the quote as a whole; its parts can be reached once it is open.
            frame
                .environment(\.keyRow, nil)
                .keyPart(.quote, says: { speaker?.words(of: quote) ?? [] }, open: open)
                .onRowTap(perform: open)
                .contextMenu { QuoteCommands(post: post, copies: copies, isInStream: isInStream) { isTranslating = true } }
                .translates(post.translatable, isPresented: $isTranslating)
                .accessibilityAction(named: Text("Show Quoted Post"), open)
        } else { frame }
    }

    private func open() { detail.openQuoted(in: copies, startsOver: isInStream) }

    private var frame: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch quote {
            case .unavailable:
                Text("The quoted post is not available.").foregroundStyle(.secondary)
            case .pending:
                Text("The quoted author still has to agree.").foregroundStyle(.secondary)
            case .post(let post):
                HStack(spacing: 6) {
                    Button { detail.openProfile(post.author, through: accountIDs, startsOver: isInStream) } label: {
                        HStack(spacing: 6) {
                            AvatarView(url: post.author.avatarURL, size: 18)
                            Text(verbatim: post.author.name).fontWeight(.semibold).lineLimit(1)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).help("Show Profile")
                    Spacer(minLength: 4)
                    TimeText(date: post.createdAt)
                }
                if let warning = post.contentWarning {
                    HStack {
                        Text(verbatim: warning)
                        Spacer()
                        Button { isRevealed.toggle() } label: { isRevealed ? Text("Hide") : Text("Show") }
                    }
                    .opens(.warning(post.id), isRevealed)
                }
                if post.contentWarning == nil || isRevealed {
                    let text = post.shownText
                    if !text.characters.isEmpty {
                        Text(text).fixedSize(horizontal: false, vertical: true)
                            .opensHashtags(of: text, through: accountIDs, startsOver: isInStream)
                            .passesRowTap()
                    }
                    if !post.media.isEmpty { MediaGrid(media: post.media, postID: post.id, hasWarning: post.isSensitive && post.contentWarning == nil, isCovered: accounts.coversMedia(of: post, for: accountIDs), original: post.webURL) }
                    if let card = post.card { CardView(card: card).contextMenu { CardCommands(card: card) } }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
    }
}
