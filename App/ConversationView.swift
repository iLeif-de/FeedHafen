import SocialCore
import SwiftUI

/// The chosen post with everything above and below it (A4).
struct ConversationView: View {
    @Environment(Detail.self) private var detail
    let model: ConversationModel
    private var conversation: Conversation { model.conversation }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: conversations are short, and jumping to the chosen post needs real heights.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(conversation.rows) { row in
                        RowView(model: model, row: row, isFocus: row.id == conversation.focusID).id(row.id)
                        Divider()
                    }
                    footer
                }
                .scrollTargetLayout()
            }
            .takesKeys(as: .page, .init(ids: { conversation.rows.filter { $0.content != .missing }.map(\.id) }, start: conversation.focusID, copies: copies, show: { proxy.scrollTo($0, anchor: .rowTop) }) { id in
                if id != conversation.focusID, case .post(let post)? = conversation.rows.first(where: { $0.id == id })?.content { detail.open(post, through: model.accountID) }
            })
            // Coming back from another page.
            .onAppear { proxy.scrollTo(conversation.focusID, anchor: .rowTop) }
            .onChange(of: conversation.rows.first?.id) {
                // Earlier posts appeared above; keep the chosen one in view.
                proxy.scrollTo(conversation.focusID, anchor: .rowTop)
            }
        }
    }

    /// Only the opened post may be known through several accounts.
    private func copies(_ id: String) -> [StreamItem.Copy] {
        if id == conversation.focusID { return model.target.copies }
        guard case .post(let post)? = conversation.rows.first(where: { $0.id == id })?.content else { return [] }
        return [.init(accountID: model.accountID, post: post)]
    }

    @ViewBuilder private var footer: some View {
        Group {
            if model.isLoading {
                ProgressView().controlSize(.small)
            } else if let problem = model.problem, problem != .postDeleted {
                VStack(spacing: 8) {
                    errorText(problem).foregroundStyle(.secondary)
                    Button("Try Again") { detail.reload() }
                }
            } else if model.problem == nil, conversation.rows.last?.id == conversation.focusID {
                Text("No replies yet").foregroundStyle(.secondary)
            }
        }
        .scaledControls()
        .frame(maxWidth: .infinity).padding(20)
    }
}

private struct RowView: View {
    @Environment(Detail.self) private var detail
    let model: ConversationModel
    let row: Conversation.Row
    let isFocus: Bool

    /// Deep replies would otherwise become too narrow.
    private var indent: CGFloat { CGFloat(min(row.depth, 5) - (row.depth > 0 ? 1 : 0)) * 16 }

    /// Only the opened post may be known through several accounts.
    private func copies(_ post: Post) -> [StreamItem.Copy] {
        isFocus ? model.target.copies : [StreamItem.Copy(accountID: model.accountID, post: post)]
    }

    private var postID: Post.ID? { if case .post(let post) = row.content { post.id } else { nil } }

    var body: some View {
        Group {
            switch row.content {
            case .post(let post):
                PostView(post: post, sharer: isFocus ? model.target.sharer : nil, copies: copies(post), showsOrigin: isFocus, canSelectText: isFocus, marksReply: false)
                    .accessibilityAction(named: Text("Show Conversation")) { detail.open(post, through: model.accountID) }
            case .missing:
                Label("A post is missing here. It was deleted or is not visible to this account.", systemImage: "questionmark.bubble")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12).padding(.trailing, 14).padding(.leading, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .keyMark(row.id, in: .page, post: postID)
        // The whole row reacts, including its margins.
        .onRowTap { if !isFocus, case .post(let post) = row.content { detail.open(post, through: model.accountID) } }
        .overlay(alignment: .leading) { if row.depth > 1 { Rectangle().fill(.quaternary).frame(width: 2) } }
        .padding(.leading, indent)
    }
}
