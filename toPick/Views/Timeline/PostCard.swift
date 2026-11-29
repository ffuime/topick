import SwiftUI

struct PostCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @Binding var post: Post
    var onDelete: () -> Void = {}

    @State private var overlayHidden = false
    @State private var pressTask: Task<Void, Never>?
    @State private var showComments = false
    @State private var showSend = false
    @State private var showReactions = false
    @State private var reportMessage: String?
    @State private var confirmDelete = false

    private var image: UIImage? {
        ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.image)
    }

    private var myReaction: String? {
        guard let uid = session.uid else { return nil }
        return post.reactions[uid]
    }

    var body: some View {
        PhotoFrame(image: image)
            .overlay {
                LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                    .opacity(overlayHidden ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                header
                    .padding(12)
                    .hideable(overlayHidden, anchor: .topLeading)
            }
            .overlay {
                if !post.caption.isEmpty {
                    CaptionText(text: post.caption)
                        .offset(y: 56)
                        .hideable(overlayHidden, anchor: .center)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if post.showTag, let title = post.topicTitle {
                    TopicTag(title: title)
                        .padding(.leading, 16)
                        .padding(.bottom, 44)
                        .padding(.trailing, 76)
                        .hideable(overlayHidden, anchor: .bottomLeading)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                actions
                    .padding(12)
                    .hideable(overlayHidden, anchor: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .onLongPressGesture(minimumDuration: 600, maximumDistance: 12) {
            } onPressingChanged: { pressing in
                pressTask?.cancel()
                if pressing {
                    pressTask = Task {
                        try? await Task.sleep(for: .milliseconds(220))
                        guard !Task.isCancelled else { return }
                        Haptics.soft()
                        withAnimation(.smooth(duration: 0.28)) { overlayHidden = true }
                    }
                } else {
                    withAnimation(.smooth(duration: 0.28)) { overlayHidden = false }
                }
            }
            .padding(.horizontal, 10)
            .sheet(isPresented: $showComments) {
                CommentsSheet(post: $post)
            }
            .sheet(isPresented: $showSend) {
                SendPostSheet(post: post)
            }
            .alert("ご報告ありがとうございます", isPresented: Binding(get: { reportMessage != nil }, set: { if !$0 { reportMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(reportMessage ?? "")
            }
            .confirmationDialog("この投稿を削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("削除", role: .destructive) {
                    Task {
                        if let id = post.id { try? await PostService.delete(postId: id) }
                        onDelete()
                    }
                }
            }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            NavigationLink(value: UserRoute(id: post.authorId)) {
                UserAvatar(id: post.authorId, size: 38)
                    .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                NavigationLink(value: UserRoute(id: post.authorId)) {
                    UserName(id: post.authorId)
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.plain)

                HStack(spacing: 3) {
                    NavigationLink(value: UserRoute(id: post.authorId)) {
                        UserName(id: post.authorId, handle: true)
                    }
                    .buttonStyle(.plain)
                    if !post.withIds.isEmpty {
                        Text("/ with")
                            .opacity(0.8)
                        ForEach(post.withIds, id: \.self) { id in
                            NavigationLink(value: UserRoute(id: id)) {
                                UserName(id: id, handle: true)
                                    .fontWeight(.semibold)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .font(.caption)
                .lineLimit(1)
            }
            .foregroundStyle(.white)
            .overlayShadow()

            Spacer(minLength: 4)

            Menu {
                Button {
                    report("inappropriate")
                } label: {
                    Label("この投稿を通報", systemImage: "exclamationmark.bubble.fill")
                }
                Button {
                    report("offTopic")
                } label: {
                    Label("トピックに即していない", systemImage: "questionmark.video.fill")
                }
                if post.authorId == session.uid {
                    Divider()
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("投稿を削除", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
                    .overlayShadow()
            }
        }
    }

    private func report(_ reason: String) {
        guard let id = post.id, let uid = session.uid else { return }
        Task { await PostService.report(postId: id, uid: uid, reason: reason) }
        reportMessage = reason == "offTopic"
            ? "トピックに即していない投稿として報告しました。"
            : "この投稿を通報しました。内容を確認します。"
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                OverlayButton(symbol: myReaction == nil ? "heart.fill" : nil, emoji: myReaction) {
                    Haptics.tap()
                    showReactions = true
                }
                .popover(isPresented: $showReactions, arrowEdge: .trailing) {
                    ReactionPicker(current: myReaction) { emoji in
                        showReactions = false
                        setReaction(emoji)
                    }
                    .presentationCompactAdaptation(.popover)
                }
                if !post.reactions.isEmpty {
                    Text(reactionSummary)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .overlayShadow()
                }
            }

            VStack(spacing: 2) {
                OverlayButton(symbol: post.commentCount > 0 ? "ellipsis.message.fill" : "message.fill") {
                    showComments = true
                }
                if post.commentCount > 0 {
                    Text("\(post.commentCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .overlayShadow()
                }
            }

            OverlayButton(symbol: "paperplane.fill") {
                showSend = true
            }
        }
    }

    private var reactionSummary: String {
        let counts = Dictionary(grouping: post.reactions.values, by: { $0 }).mapValues(\.count)
        let top = counts.sorted { $0.value > $1.value }.prefix(2).map(\.key).joined()
        return "\(top) \(post.reactions.count)"
    }

    private func setReaction(_ emoji: String?) {
        guard let uid = session.uid, let id = post.id else { return }
        withAnimation(.bouncy) {
            if let emoji { post.reactions[uid] = emoji } else { post.reactions.removeValue(forKey: uid) }
        }
        Task { await PostService.react(postId: id, authorId: post.authorId, uid: uid, emoji: emoji) }
    }
}

/// 写真上の丸いガラスボタン
struct OverlayButton: View {
    var symbol: String?
    var emoji: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let emoji {
                    Text(emoji).font(.system(size: 22))
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 46, height: 46)
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
    }
}

struct ReactionPicker: View {
    let current: String?
    let onSelect: (String?) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PostService.reactionEmojis, id: \.self) { emoji in
                Button {
                    Haptics.tap()
                    onSelect(current == emoji ? nil : emoji)
                } label: {
                    Text(emoji)
                        .font(.system(size: 28))
                        .frame(width: 44, height: 44)
                        .background(current == emoji ? Color.secondary.opacity(0.25) : .clear, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
    }
}

private struct Hideable: ViewModifier {
    let hidden: Bool
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(hidden ? 0.82 : 1, anchor: anchor)
            .opacity(hidden ? 0 : 1)
            .allowsHitTesting(!hidden)
    }
}

extension View {
    func hideable(_ hidden: Bool, anchor: UnitPoint) -> some View {
        modifier(Hideable(hidden: hidden, anchor: anchor))
    }
}
