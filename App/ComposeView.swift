import PhotosUI
import SocialCore
import SwiftUI
import UniformTypeIdentifiers

/// Keys that choose a suggestion.
enum ComposeKey { case next, previous, accept, close }

/// Writes a new post or a reply, looking like the finished post (A5, A13).
struct ComposeView: View {
    @Environment(\.textSize) private var textSize
    @Environment(Composer.self) private var composer
    @Bindable var model: ComposeModel
    @State private var inserter = TextInserter()
    @State private var isChoosingFile = false
    @State private var isChoosingPhoto = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isUnreadable = false
    @State private var isAskingToClose = false
    @State private var isAskingForAltText = false
    @State private var isMentioning = false
    @State private var isLinking = false
    @State private var isTargeted = false
    @State private var cursor: Int?
    @State private var suggestions: [Author] = []
    @State private var chosen = 0
    /// Where suggestions were closed with Escape.
    @State private var refusedPlace: Int?

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let post = model.answered.first?.post { original(post) }
                    draft
                }
                .padding(20)
            }
            // A click on the empty area below the text continues writing.
            .background { Color.clear.contentShape(.rect).onTapGesture { inserter.focus() } }
            if !suggestions.isEmpty { suggestionList }
            if let message {
                Label { message } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    .scaledFont(.callout).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(.orange.opacity(0.1))
            }
            Divider()
            tools
        }
        .windowSize(width: 620, height: 540)
        .background(.background)
        .overlay { if isTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3).allowsHitTesting(false) } }
        .disabled(model.isSending)
        .interactiveDismissDisabled()
        .onAppear { Task { inserter.focus() } }
        .task(id: typed?.query) { await suggest() }
        .task(id: model.previewLink) {
            // Waits until the address is finished.
            guard model.previewLink != nil, (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
            await model.loadPreview()
        }
        .onChange(of: model.accountID) { if let account = model.account { composer.loadRules(account) } }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: PictureFile.readableTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { add(urls) }
        }
        .photosPicker(isPresented: $isChoosingPhoto, selection: $photos, matching: .images)
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            Task { for item in items { add([(try? await item.loadTransferable(type: Data.self)) ?? Data()]) } }
        }
        .dropDestination(for: URL.self) { urls, _ in add(urls); return true } isTargeted: { isTargeted = $0 }
        .alert("This picture could not be read.", isPresented: $isUnreadable) { Button("OK", role: .cancel) {} }
        .confirmationDialog("Discard this post?", isPresented: $isAskingToClose) {
            Button("Discard", role: .destructive) { composer.close() }
        } message: { Text("What you have written will be lost.") }
        .confirmationDialog("Send without a description?", isPresented: $isAskingForAltText) {
            Button("Send Anyway") { send() }
            Button("Add Description", role: .cancel) {}
        } message: { Text("At least one picture has no description. People who cannot see it will not know what it shows.") }
    }

    private func send() { Task { await model.send() } }

    private func close() {
        if !suggestions.isEmpty { (refusedPlace, suggestions) = (typed?.range.location, []) }
        else if model.hasContent { isAskingToClose = true } else { composer.close() }
    }

    // MARK: Suggestions while typing a mention

    private var typed: TypedMention? {
        guard let cursor, let mention = TypedMention.find(in: model.text, cursor: cursor), mention.range.location != refusedPlace else { return nil }
        return mention
    }

    private func suggest() async {
        guard let query = typed?.query else {
            suggestions = []
            if cursor.flatMap({ TypedMention.find(in: model.text, cursor: $0) }) == nil { refusedPlace = nil }
            return
        }
        guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
        let people = (try? await model.findPeople(query)) ?? []
        guard !Task.isCancelled else { return }
        // Nothing to suggest once the name is complete.
        suggestions = people.contains { $0.handle.lowercased() == query.lowercased() } ? [] : Array(people.prefix(5))
        chosen = 0
    }

    private func mention(_ person: Author) {
        if let range = typed?.range { inserter.replace(range, with: "@\(person.handle) ") }
        suggestions = []
    }

    private var suggestionKeys: ((ComposeKey) -> Void)? { suggestions.isEmpty ? nil : { handle($0) } }

    private func handle(_ key: ComposeKey) {
        guard !suggestions.isEmpty else { return }
        switch key {
        case .next: chosen = min(chosen + 1, suggestions.count - 1)
        case .previous: chosen = max(chosen - 1, 0)
        case .accept: mention(suggestions[min(chosen, suggestions.count - 1)])
        case .close: close()
        }
    }

    private var suggestionList: some View {
        VStack(spacing: 2) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, person in
                Button { mention(person) } label: { PersonRow(person: person) }
                    .buttonStyle(.plain)
                    .background(index == chosen ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 6))
                    .accessibilityAddTraits(index == chosen ? .isSelected : [])
            }
        }
        .padding(6)
        .background(.background, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary) }
        .padding(.leading, 76).padding(.trailing, 20).padding(.bottom, 8)
    }

    private func add(_ pictures: [Data]) {
        for data in pictures where !model.addPicture(data) { isUnreadable = true }
    }

    private func add(_ urls: [URL]) {
        for url in urls {
            let isOpen = url.startAccessingSecurityScopedResource()
            defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
            add([(try? Data(contentsOf: url)) ?? Data()])
        }
    }

    private var title: Text {
        if model.isReply { model.privateReaders == nil ? Text("Reply") : Text("Private Reply") } else if !model.quoted.isEmpty { Text("Quote") } else if model.isForward { Text("Pass On") } else { Text("New Post") }
    }

    // MARK: Bars

    private var bar: some View {
        HStack {
            Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
            Spacer()
            if model.isSending { ProgressView().controlSize(.small) }
            Button("Send") { model.lacksAltText ? isAskingForAltText = true : send() }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(model.blocker != nil)
        }
        .overlay { title.scaledFont(.body, .bold) }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var tools: some View {
        HStack(spacing: 4) {
            Menu {
                Button("From Photos…", systemImage: "photo.on.rectangle") { isChoosingPhoto = true }
                Button("From a File…", systemImage: "folder") { isChoosingFile = true }
            } label: { ToolIcon(name: "photo") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Add Picture").accessibilityLabel("Add Picture").disabled(model.poll != nil)
            tool("Mention Someone", "at") { isMentioning = true }
                .popover(isPresented: $isMentioning, arrowEdge: .top) {
                    MentionSearch(model: model) { isMentioning = false; inserter.insert("@\($0.handle) ") }
                }
            tool("Insert Hashtag", "number") { inserter.insert("#") }
            tool("Insert Link", "link") { isLinking = true }
                .popover(isPresented: $isLinking, arrowEdge: .top) {
                    LinkEntry { isLinking = false; inserter.insert($0 + " ") }
                }
            #if os(macOS) // the keyboard of iPhone and iPad has its own key
            tool("Insert Emoji", "face.smiling") { inserter.showEmoji() }
            #endif
            if model.rules.maxPollOptions > 0 {
                tool("Poll", "chart.bar.xaxis", isOn: model.poll != nil) { model.poll = model.poll == nil ? PollDraft() : nil }
                    .disabled(!model.pictures.isEmpty && model.poll == nil)
            }
            if model.rules.offersWarning {
                tool("Content warning", "exclamationmark.triangle", isOn: model.hasWarning) { model.hasWarning.toggle() }
                    .accessibilityAddTraits(model.hasWarning ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Text(model.remaining, format: .number).monospacedDigit().foregroundStyle(model.remaining < 0 ? .red : .secondary)
                .accessibilityLabel(Text("\(model.remaining) characters left"))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    private func tool(_ title: LocalizedStringKey, _ icon: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { ToolIcon(name: icon, isOn: isOn) }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    // MARK: The post

    private func original(_ post: Post) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                AvatarView(url: post.author.avatarURL, size: 44)
                // Leads from the post to the reply.
                Capsule().fill(.quaternary).frame(width: 2).frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(verbatim: post.author.name).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                    Text(verbatim: "@\(post.author.handle)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                if post.isPrivate { PrivateLabel() }
                Text(post.text).foregroundStyle(.secondary).lineLimit(6)
            }
            .padding(.bottom, 18)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var draft: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(url: model.account?.avatarURL, size: 44)
            VStack(alignment: .leading, spacing: 10) {
                // On a narrow screen the account would lose its name.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        accountMenu
                        Spacer(minLength: 0)
                        choices
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        accountMenu
                        HStack(spacing: 10) { choices }
                    }
                }
                if model.rules.offersWarning, model.hasWarning {
                    HStack {
                        Image(systemName: "exclamationmark.triangle")
                        TextField("What should people be warned about?", text: $model.warning).textFieldStyle(.plain)
                    }
                    .padding(8).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                }
                PostTextEditor(text: $model.text, marks: model.marks, inserter: inserter, startsAtTop: model.isForward, addPictures: add, cursorMoved: { cursor = $0 }, handleKey: suggestionKeys)
                    .overlay(alignment: .topLeading) {
                        if model.text.isEmpty {
                            (model.isReply ? Text("Write your reply") : model.quoted.isEmpty && !model.isForward ? Text("What would you like to share?") : Text("Add your comment"))
                                .font(PostTextEditor.swiftUIFont(textSize)).foregroundStyle(.tertiary).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                if let readers = model.privateReaders {
                    Label {
                        readers.isEmpty ? Text("Nobody is mentioned. Only you will see this post.") : Text("Only visible to \(readers.formatted(.list(type: .and)))")
                    } icon: { Image(systemName: "lock.fill") }
                        .scaledFont(.callout).foregroundStyle(.purple)
                }
                if !model.pictures.isEmpty {
                    PictureRows(ratios: model.pictures.map(\.aspectRatio)) {
                        ForEach(model.pictures) { PictureTile(model: model, picture: $0) }
                    }
                }
                if model.isPreparing { Label { Text("Fetching the pictures…") } icon: { ProgressView().controlSize(.small) }.foregroundStyle(.secondary) }
                if let post = model.quoted.first?.post { QuoteView(quote: .post(post.quoted)).allowsHitTesting(false) }
                VStack(alignment: .leading, spacing: 4) {
                    if model.losesContent { Text("Videos, polls and quotes do not come along.") }
                    if model.losesWarning { Text("The original has a warning. Here the pictures are visible to everybody at once.") }
                    if model.losesPicture { Text("Not every picture could be fetched.") }
                }
                .scaledFont(.callout).foregroundStyle(.secondary)
                if model.poll != nil { PollEditor(model: model) }
                if let preview = model.preview { DraftCard(preview: preview, isRemovable: model.attachesCard) { model.removePreview() }.id(preview.id) }
            }
        }
    }

    @ViewBuilder private var choices: some View {
        if !model.visibilities.isEmpty { visibilityMenu }
        PostOptions(model: model, recent: composer.lastLanguage)
    }

    /// The acting account, in the place where the author will stand.
    private var accountMenu: some View {
        Menu {
            Picker("Account", selection: $model.accountID) {
                ForEach(model.choices) { Text(verbatim: "\($0.service.name) · @\($0.handle)").tag($0.id) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(verbatim: model.account?.name ?? "").fontWeight(.semibold).lineLimit(1)
                    Image(systemName: "chevron.down").scaledFont(.small).foregroundStyle(.secondary)
                }
                Text(verbatim: model.account.map { "\($0.service.name) · @\($0.handle)" } ?? "").scaledFont(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Choose Account")
    }

    private var visibilityMenu: some View {
        Menu {
            Picker("Visible to", selection: $model.visibility) {
                ForEach(model.visibilities, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: model.visibility.symbol)
                Text(model.visibility.title)
                Image(systemName: "chevron.down").scaledFont(.small)
            }
            .scaledFont(.callout).foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.quaternary.opacity(0.5), in: .capsule).contentShape(.capsule)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Visible to")
    }

    /// What went wrong, or why sending is not possible.
    private var message: Text? {
        if let problem = model.problem { return Text(sendMessage(problem)) }
        return model.blocker.flatMap(blockerMessage).map { Text($0) }
    }
}

private extension SocialCore.Visibility {
    var title: LocalizedStringKey {
        switch self {
        case .everyone: "Everyone"
        case .unlisted: "Everyone, unlisted"
        case .followers: "Followers"
        case .mentioned: "Mentioned people"
        }
    }
    var symbol: String {
        switch self {
        case .everyone: "globe"
        case .unlisted: "moon"
        case .followers: "person.2"
        case .mentioned: "at"
        }
    }
}

/// Languages a post can be marked with, in the app and in Shortcuts.
enum PostLanguage {
    static let all = Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter { $0.count == 2 && Locale.current.localizedString(forLanguageCode: $0) != nil }
        .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }

    /// As set in the system, and English.
    static var ofPerson: [String] {
        var seen: Set<String> = []
        return (Locale.preferredLanguages + ["en"]).map(SpokenLanguage.base).filter { seen.insert($0).inserted }
    }

    static func name(_ language: String) -> String { Locale.current.localizedString(forIdentifier: language) ?? language }
}

/// What holds for this post only; as long as nothing is chosen, the account decides (A33).
private struct PostOptions: View {
    @Bindable var model: ComposeModel
    let recent: String?

    var body: some View {
        Menu {
            if model.offersLanguage {
                Menu("Language") {
                    ForEach(usual, id: \.self, content: choice)
                    Divider()
                    Menu("More Languages") { ForEach(PostLanguage.all, id: \.self, content: choice) }
                }
            }
            if model.offersHiding {
                Toggle("Cover Pictures", isOn: Binding { model.hidesPictures || model.mustHidePictures } set: { model.hidesPictures = $0 }).disabled(model.mustHidePictures)
            }
            if model.offersReplyRule {
                Menu("Who Can Reply") {
                    if let rule = model.accountReplies { Toggle("As in the Account", isOn: picks(rule)) }
                    Toggle("Everyone", isOn: picks(.everyone))
                    Toggle("Nobody", isOn: picks(.nobody))
                    Divider()
                    Toggle("Mentioned people", isOn: group(.mentioned))
                    Toggle("Followers", isOn: group(.followers))
                    Toggle("People You Follow", isOn: group(.following))
                }
            }
            if !model.quoteRules.isEmpty {
                Picker("Who Can Quote", selection: $model.quotes) {
                    ForEach(model.quoteRules, id: \.self) { $0.title.tag($0) }
                }
                .pickerStyle(.menu)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isRestricted ? "hand.raised" : "slider.horizontal.3")
                if model.offersLanguage { Text(verbatim: SpokenLanguage.base(model.language).uppercased()) }
                Image(systemName: "chevron.down").scaledFont(.small)
            }
            .scaledFont(.callout).foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.quaternary.opacity(0.5), in: .capsule).contentShape(.capsule)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Options for This Post").accessibilityLabel("Options for This Post")
        .accessibilityValue(Text(verbatim: model.offersLanguage ? PostLanguage.name(model.language) : ""))
    }

    /// Fewer people than usual may answer or quote.
    private var isRestricted: Bool { model.offersReplyRule && !model.replies.isEveryone || !model.quoteRules.isEmpty && model.quotes != .everyone }

    private func picks(_ rule: ReplyRule) -> Binding<Bool> { Binding { model.replies == rule } set: { _ in model.replies = rule } }

    private func group(_ group: ReplyRule.Group) -> Binding<Bool> {
        Binding { model.replies.groups.contains(group) && !model.replies.hasLists } set: { isOn in
            let chosen = model.replies.hasLists ? [] : model.replies.groups
            model.replies = .only(isOn ? chosen.union([group]) : chosen.subtracting([group]))
        }
    }

    private func choice(_ language: String) -> some View {
        Toggle(isOn: Binding { model.language == language } set: { _ in model.language = language }) { Text(verbatim: PostLanguage.name(language)) }
    }

    /// The current one first, then those of the person.
    private var usual: [String] {
        var seen: Set<String> = []
        return ([model.language, recent].compactMap(\.self) + PostLanguage.ofPerson).filter { seen.insert($0).inserted }
    }

}

private extension QuoteRule {
    var title: Text {
        switch self {
        case .everyone: Text("Everyone")
        case .followers: Text("Followers")
        case .nobody: Text("Nobody")
        }
    }
}

private struct ToolIcon: View {
    let name: String
    var isOn = false
    var body: some View {
        Image(systemName: name).font(.system(size: 16))
            .foregroundStyle(isOn ? Color.white : Color.accentColor)
            .frame(width: 34, height: 30)
            .background(isOn ? Color.accentColor : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
    }
}

/// A picture in the draft, in the size and shape the post will have.
private struct PictureTile: View {
    let model: ComposeModel
    let picture: ComposeModel.Picture
    @State private var image: CGImage?
    @State private var isDescribing = false

    private var hasText: Bool { !picture.altText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Color.secondary.opacity(0.12)
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() } }
            .clipShape(.rect(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                Button { model.removePicture(picture.id) } label: {
                    Image(systemName: "xmark").scaledFont(.small, .bold).foregroundStyle(.white).frame(width: 24, height: 24).background(.black.opacity(0.65), in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain).padding(8).help("Remove Picture").accessibilityLabel("Remove Picture")
            }
            .overlay(alignment: .bottomLeading) {
                Button { isDescribing = true } label: {
                    Label { hasText ? Text(verbatim: "ALT") : Text("Description") } icon: { Image(systemName: hasText ? "checkmark" : "plus") }
                        .scaledFont(.small, .bold).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.65), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).padding(8)
                .help("Describe the picture for people who cannot see it")
                .popover(isPresented: $isDescribing) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Describe the picture for people who cannot see it").scaledFont(.callout).foregroundStyle(.secondary)
                        TextField("Description", text: Binding { picture.altText } set: { model.setAltText($0, for: picture.id) }, axis: .vertical)
                            .lineLimit(4...8).textFieldStyle(.roundedBorder)
                        HStack { Spacer(); Button("Done") { isDescribing = false }.keyboardShortcut(.defaultAction) }
                    }
                    .padding().frame(width: 320)
                }
            }
            .task { image = await picture.preview() }
    }
}

private struct PersonRow: View {
    let person: Author
    var body: some View {
        HStack(spacing: 8) {
            AvatarView(url: person.avatarURL, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: person.name).fontWeight(.medium).lineLimit(1)
                Text(verbatim: "@\(person.handle)").scaledFont(.small).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(4).contentShape(.rect)
    }
}

/// The page behind a link, as the post will show it.
private struct DraftCard: View {
    let preview: LinkPreview
    /// False if the service makes the card itself.
    let isRemovable: Bool
    let remove: () -> Void
    @State private var picture: CGImage?

    var body: some View {
        CardView(card: preview.card, picture: picture, hasButton: isRemovable)
            .allowsHitTesting(false)
            .overlay(alignment: .topTrailing) {
                if isRemovable {
                    Button("Remove Link Preview", systemImage: "xmark.circle.fill", action: remove)
                        .labelStyle(.iconOnly).buttonStyle(.plain).scaledFont(.title3).foregroundStyle(.secondary).padding(8).help("Remove Link Preview")
                }
            }
            .task(id: preview.image?.count) { picture = await preview.thumbnail() }
    }
}

private struct PollEditor: View {
    @Bindable var model: ComposeModel

    var body: some View {
        if let poll = model.poll {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(poll.options.enumerated()), id: \.element.id) { index, option in
                    HStack(spacing: 8) {
                        Image(systemName: poll.allowsSeveral ? "square" : "circle").foregroundStyle(.secondary)
                        TextField("Answer \(index + 1)", text: Binding { option.text } set: { text in
                            if let place = model.poll?.options.firstIndex(where: { $0.id == option.id }) { model.poll?.options[place].text = text }
                        })
                        .textFieldStyle(.plain)
                        if poll.options.count > 2 {
                            Button("Remove Answer", systemImage: "xmark") { model.poll?.options.removeAll { $0.id == option.id } }
                                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    .padding(8).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                }
                HStack(spacing: 14) {
                    if poll.options.count < model.rules.maxPollOptions {
                        Button("Add Answer", systemImage: "plus") { model.poll?.options.append(.init()) }.buttonStyle(.borderless)
                    }
                    Spacer(minLength: 0)
                    Toggle("Several answers", isOn: Binding { model.poll?.allowsSeveral ?? false } set: { model.poll?.allowsSeveral = $0 })
                    Picker("Ends after", selection: Binding { model.poll?.duration ?? 86_400 } set: { model.poll?.duration = $0 }) {
                        ForEach(model.rules.pollDurations, id: \.self) { Text(Duration.seconds($0), format: .units(allowed: [.days, .hours, .minutes], width: .wide)).tag($0) }
                    }
                    .fixedSize()
                }
                .scaledFont(.callout)
            }
            .padding(10)
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
        }
    }
}

private struct MentionSearch: View {
    let model: ComposeModel
    let choose: (Author) -> Void
    @State private var query = ""
    @State private var found: [Author] = []
    @State private var hasFailed = false
    @State private var isEmpty = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search for a person", text: $query).textFieldStyle(.roundedBorder)
                .onSubmit { if let first = found.first { choose(first) } }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(found) { person in
                        Button { choose(person) } label: {
                            PersonRow(person: person)
                        }
                        .buttonStyle(.plain)
                    }
                    if hasFailed { Text("The search did not work.").foregroundStyle(.secondary) } else if isEmpty { Text("Nobody found.").foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12).frame(width: 300, height: 280)
        .task(id: query) {
            // Waits for a pause in typing.
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            do {
                let people = try await model.findPeople(query)
                guard !Task.isCancelled else { return }
                (found, hasFailed, isEmpty) = (people, false, people.isEmpty && !query.isEmpty)
            } catch { if !Task.isCancelled { (found, hasFailed) = ([], true) } }
        }
    }
}

private struct LinkEntry: View {
    let insert: (String) -> Void
    @State private var address = ""

    var body: some View {
        HStack {
            TextField("Web address", text: $address, prompt: Text(verbatim: "https://")).textFieldStyle(.roundedBorder).onSubmit(finish)
            Button("Insert", action: finish).disabled(ComposeModel.webAddress(address) == nil)
        }
        .padding(12).frame(width: 360)
    }

    private func finish() { if let link = ComposeModel.webAddress(address) { insert(link) } }
}
