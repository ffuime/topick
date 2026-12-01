import SwiftUI
import FirebaseFirestore

struct ChatRoute: Hashable {
    let otherId: String
    /// 引用して返信する文 (自分の投稿へのコメントなど)
    var quote: String? = nil
}

struct MessagesView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(UserCache.self) private var users
    @State private var path = NavigationPath()
    @State private var showNew = false
    @State private var hideTarget: Conversation?

    private var visible: [Conversation] {
        guard let uid = session.uid else { return [] }
        let list = session.conversations.filter { !$0.isHidden(for: uid) && !session.isBlocked($0.other(than: uid)) }
        return list.filter { $0.isPinned(by: uid) } + list.filter { !$0.isPinned(by: uid) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if visible.isEmpty {
                    ScrollView {
                        ContentUnavailableView {
                            Label("メッセージはありません", systemImage: "paperplane")
                        } description: {
                            Text("投稿の紙飛行機ボタンから、友だちに写真を送ってみましょう")
                        } actions: {
                            Button("新規メッセージ") { showNew = true }
                                .buttonStyle(.glass)
                        }
                        .padding(.top, 80)
                    }
                } else {
                    List {
                        ForEach(visible) { conv in
                            row(conv)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .refreshable { await refresh() }
            .navigationTitle("メッセージ")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNew = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("新規メッセージ")
                }
            }
            .navigationDestination(for: ChatRoute.self) { route in
                ChatView(otherId: route.otherId, initialQuote: route.quote)
            }
            .navigationDestination(for: UserRoute.self) { route in
                ProfileView(uid: route.id)
            }
            .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
            .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
            .navigationDestination(for: PostRoute.self) { route in
                PostDetailView(postId: route.id)
            }
            .sheet(isPresented: $showNew) {
                NewMessageSheet { friend in
                    showNew = false
                    router.openChat(ChatRoute(otherId: friend))
                }
            }
            .alert(
                "リストから削除しますか？",
                isPresented: Binding(get: { hideTarget != nil }, set: { if !$0 { hideTarget = nil } })
            ) {
                Button("削除", role: .destructive) {
                    if let id = hideTarget?.id, let uid = session.uid {
                        Task { await ChatService.hide(cid: id, me: uid) }
                    }
                    hideTarget = nil
                }
                Button("キャンセル", role: .cancel) { hideTarget = nil }
            } message: {
                Text("メッセージの内容は削除されません。新しいメッセージが届くと、また表示されます。")
            }
        }
        .task(id: session.conversations.count) {
            guard let uid = session.uid else { return }
            await users.load(session.conversations.map { $0.other(than: uid) })
        }
    }

    private func refresh() async {
        guard let uid = session.uid else { return }
        for id in session.conversations.map({ $0.other(than: uid) }) {
            await users.load(id, force: true)
        }
    }

    @ViewBuilder
    private func row(_ conv: Conversation) -> some View {
        let uid = session.uid ?? ""
        let other = conv.other(than: uid)
        let unread = conv.unreadCount(for: uid)
        let pinned = conv.isPinned(by: uid)

        Button {
            router.openChat(ChatRoute(otherId: other))
        } label: {
            HStack(spacing: 12) {
                UserAvatar(id: other, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        UserName(id: other)
                            .font(.body.weight(unread > 0 ? .bold : .semibold))
                        if pinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Spacer()
                        if let at = conv.lastAt {
                            Text(DayClock.relative(at))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Text((conv.lastSenderId == uid ? "あなた: " : "") + (conv.lastMessage ?? ""))
                            .font(.subheadline)
                            .foregroundStyle(unread > 0 ? .primary : .secondary)
                            .lineLimit(2)
                        Spacer()
                        if unread > 0 {
                            Text("\(unread)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.brand, in: Capsule())
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // ラベルなしのアイコンだけ。引ききるとアイコンが端に寄る
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                hideTarget = conv
            } label: {
                Image(systemName: "minus.circle.fill")
            }
            .tint(.red)
            .accessibilityLabel("リストから削除")
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if unread > 0 {
                Button {
                    guard let id = conv.id else { return }
                    Task { await ChatService.markRead(cid: id, me: uid) }
                } label: {
                    Image(systemName: "envelope.open.fill")
                }
                .tint(.blue)
                .accessibilityLabel("既読にする")
            }
            Button {
                guard let id = conv.id else { return }
                Task { await ChatService.setPinned(cid: id, me: uid, pinned: !pinned) }
            } label: {
                Image(systemName: pinned ? "pin.slash.fill" : "pin.fill")
            }
            .tint(.orange)
            .accessibilityLabel(pinned ? "固定を解除" : "固定")
        }
    }
}

struct NewMessageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSelect: (String) -> Void
    @State private var selection: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                FriendGrid(selection: $selection, multiple: false)
                    .padding()
            }
            .navigationTitle("新規メッセージ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .onChange(of: selection) { _, new in
                if let id = new.first { onSelect(id) }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Chat

@MainActor
@Observable
final class ChatStore {
    var messages: [ChatMessage] = []
    var loaded = false
    @ObservationIgnored private var listener: ListenerRegistration?

    func start(cid: String) {
        listener?.remove()
        let l = FS.conversations.document(cid).collection("messages")
            .order(by: "createdAt")
            .limit(toLast: 150)
            .addSnapshotListener { [weak self] snap, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.messages = snap?.documents.compactMap { try? $0.data(as: ChatMessage.self) } ?? []
                    self.loaded = true
                }
            }
        listener = l
    }

    func stop() {
        listener?.remove()
        listener = nil
    }
}

struct ChatView: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    let otherId: String
    var initialQuote: String? = nil

    @State private var store = ChatStore()
    @State private var quote: String?
    @State private var quoteApplied = false
    @State private var text = ""
    @State private var replyTo: ChatMessage?
    @State private var sending = false
    @State private var openPostId: String?
    @State private var reactingTo: ChatMessage?
    @FocusState private var focused: Bool

    private var cid: String { ChatService.conversationId(session.uid ?? "", otherId) }

    private var conversation: Conversation? {
        session.conversations.first { $0.id == cid }
    }

    /// 相手が既読にした自分の最後のメッセージ
    private var lastReadMineId: String? {
        guard let uid = session.uid, let readAt = conversation?.readAt?[otherId] else { return nil }
        return store.messages.last { $0.senderId == uid && $0.createdAt <= readAt }?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if store.loaded && store.messages.isEmpty {
                        VStack(spacing: 10) {
                            UserAvatar(id: otherId, size: 72)
                            UserName(id: otherId).font(.headline)
                            Text("メッセージを送ってみましょう")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 60)
                    }
                    ForEach(Array(store.messages.enumerated()), id: \.element.id) { index, message in
                        let mine = message.senderId == session.uid
                        let prev = index > 0 ? store.messages[index - 1] : nil
                        let next = index + 1 < store.messages.count ? store.messages[index + 1] : nil
                        if prev == nil || message.createdAt.timeIntervalSince(prev!.createdAt) > 3600 {
                            Text(message.createdAt.formatted(.dateTime.month().day().hour().minute()))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.top, 12)
                                .padding(.bottom, 4)
                        }
                        MessageRow(
                            message: message,
                            mine: mine,
                            myId: session.uid ?? "",
                            showAvatar: !mine && next?.senderId != message.senderId,
                            showRead: mine && message.id != nil && message.id == lastReadMineId,
                            onReply: { reply(to: message) },
                            onTapReply: {
                                if let rid = message.replyToId {
                                    withAnimation { proxy.scrollTo(rid, anchor: .center) }
                                }
                            },
                            onOpenPost: { openPostId = $0 },
                            onReact: { emoji in react(message, emoji: emoji) },
                            onMoreReactions: { reactingTo = message }
                        )
                        .id(message.id)
                        .padding(.top, prev?.senderId == message.senderId ? 0 : 6)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .refreshable {
                store.start(cid: cid)
                try? await Task.sleep(for: .milliseconds(400))
            }
            .onChange(of: store.messages.count) {
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                Task { await ChatService.markRead(cid: cid, me: session.uid ?? "") }
            }
            .safeAreaInset(edge: .bottom) {
                composer
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavigationLink(value: UserRoute(id: otherId)) {
                    HStack(spacing: 8) {
                        UserAvatar(id: otherId, size: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            UserName(id: otherId).font(.subheadline.weight(.semibold))
                            UserName(id: otherId, handle: true).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .navigationDestination(item: $openPostId) { id in
            PostDetailView(postId: id)
        }
        .sheet(item: $reactingTo) { message in
            ReactionSheet(reactions: message.reactions ?? [:], current: message.reactions?[session.uid ?? ""]) { emoji in
                reactingTo = nil
                react(message, emoji: emoji)
            }
        }
        .task {
            if !quoteApplied {
                quoteApplied = true
                quote = initialQuote
                if initialQuote != nil { focused = true }
            }
            store.start(cid: cid)
            await ChatService.markRead(cid: cid, me: session.uid ?? "")
        }
        .onDisappear { store.stop() }
    }

    private var composer: some View {
        VStack(spacing: 6) {
            if let quote, replyTo == nil {
                HStack(spacing: 8) {
                    Rectangle().fill(Color.brand).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("コメントに返信")
                            .font(.caption.weight(.semibold))
                        Text(quote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        withAnimation(.snappy) { self.quote = nil }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .frame(height: 34)
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let replyTo {
                HStack(spacing: 8) {
                    Rectangle().fill(Color.brand).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(replyTo.senderId == session.uid ? "自分に返信" : "\(users.users[replyTo.senderId]?.displayName ?? "")に返信")
                            .font(.caption.weight(.semibold))
                        Text(ChatService.preview(of: replyTo))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        withAnimation(.snappy) { self.replyTo = nil }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .frame(height: 34)
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            ComposerBar(text: $text, placeholder: "メッセージ", sending: sending, focus: $focused) {
                send()
            }
        }
        .padding(.top, 4)
    }

    private func reply(to message: ChatMessage) {
        Haptics.tap()
        withAnimation(.snappy) { replyTo = message }
        focused = true
    }

    private func react(_ message: ChatMessage, emoji: String?) {
        guard let uid = session.uid, let mid = message.id else { return }
        if let i = store.messages.firstIndex(where: { $0.id == mid }) {
            withAnimation(.bouncy) {
                var r = store.messages[i].reactions ?? [:]
                if let emoji { r[uid] = emoji } else { r.removeValue(forKey: uid) }
                store.messages[i].reactions = r
            }
        }
        Task { await ChatService.react(cid: cid, messageId: mid, uid: uid, emoji: emoji) }
    }

    private func send() {
        guard let uid = session.uid else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let reply = replyTo
        let quoted = reply == nil ? quote : nil
        text = ""
        withAnimation(.snappy) {
            replyTo = nil
            quote = nil
        }
        sending = true
        Task {
            do {
                try await ChatService.send(from: uid, to: otherId, text: body, replyTo: reply, quote: quoted)
            } catch {
                text = body
            }
            sending = false
        }
    }
}

/// メッセージの吹き出し。自分・相手どちらも左スワイプで返信
struct MessageRow: View {
    let message: ChatMessage
    let mine: Bool
    let myId: String
    let showAvatar: Bool
    let showRead: Bool
    let onReply: () -> Void
    let onTapReply: () -> Void
    let onOpenPost: (String) -> Void
    let onReact: (String?) -> Void
    let onMoreReactions: () -> Void

    @State private var offset: CGFloat = 0
    @State private var triggered = false
    /// スワイプ直後のタップ (指を離した時) で投稿が開かないようにする
    @State private var lastSwipeEnd = Date.distantPast
    @State private var swiping = false
    private let threshold: CGFloat = 60

    private var quickEmojis: [String] { ["❤️", "😂", "😮", "😭", "👍"] }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            if mine { Spacer(minLength: 56) }
            if !mine {
                Group {
                    if showAvatar {
                        NavigationLink(value: UserRoute(id: message.senderId)) {
                            UserAvatar(id: message.senderId, size: 28)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: 28, height: 28)
            }
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if let preview = message.replyPreview {
                    Button(action: onTapReply) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrowshape.turn.up.left.fill")
                                .font(.system(size: 9))
                            Text(preview)
                                .lineLimit(1)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                bubbleContent
                    .contextMenu {
                        ControlGroup {
                            ForEach(quickEmojis, id: \.self) { emoji in
                                Button(emoji) { onReact(message.reactions?[myId] == emoji ? nil : emoji) }
                            }
                        }
                        .controlGroupStyle(.compactMenu)
                        Button {
                            onMoreReactions()
                        } label: {
                            Label("ほかの絵文字でリアクション", systemImage: "face.smiling")
                        }
                        Button {
                            onReply()
                        } label: {
                            Label("返信", systemImage: "arrowshape.turn.up.left")
                        }
                        if !message.text.isEmpty {
                            Button {
                                UIPasteboard.general.string = message.text
                            } label: {
                                Label("コピー", systemImage: "doc.on.doc")
                            }
                        }
                    }
                if let reactions = message.reactions, !reactions.isEmpty {
                    reactionChips(reactions)
                }
                if showRead {
                    Text("既読")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            if !mine { Spacer(minLength: 56) }
        }
        .offset(x: offset)
        .overlay(alignment: .trailing) {
            // 引くほど大きくなる返信アイコン
            let progress = min(-offset / threshold, 1)
            Image(systemName: "arrowshape.turn.up.left.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(triggered ? Color.brand : Color.secondary)
                .scaleEffect(0.3 + progress * 0.9)
                .opacity(Double(progress))
                .padding(.trailing, 6)
                .allowsHitTesting(false)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    let dx = value.translation.width
                    guard swiping || (dx < 0 && abs(dx) > abs(value.translation.height) * 1.4) else { return }
                    swiping = true
                    offset = max(min(dx, 0) * 0.6, -(threshold + 28))
                    let now = -offset >= threshold
                    if now != triggered {
                        triggered = now
                        if now { Haptics.tap() }
                    }
                }
                .onEnded { _ in
                    if swiping { lastSwipeEnd = .now }
                    if triggered { onReply() }
                    triggered = false
                    swiping = false
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { offset = 0 }
                }
        )
    }

    @ViewBuilder
    private var bubbleContent: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            if let postId = message.postId {
                AttachedPostView(message: message)
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .onTapGesture {
                        guard !swiping, Date.now.timeIntervalSince(lastSwipeEnd) > 0.4 else { return }
                        onOpenPost(postId)
                    }
                    .accessibilityAddTraits(.isButton)
            }
            if !message.text.isEmpty {
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(mine ? .white : .primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(mine ? Color.brand : Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            }
        }
    }

    private func reactionChips(_ reactions: [String: String]) -> some View {
        let counts = Dictionary(grouping: reactions.values, by: { $0 }).mapValues(\.count)
        let sorted = counts.sorted { $0.value > $1.value }
        return HStack(spacing: 4) {
            ForEach(sorted, id: \.key) { item in
                let isMine = reactions[myId] == item.key
                Button {
                    onReact(isMine ? nil : item.key)
                } label: {
                    HStack(spacing: 2) {
                        Text(item.key)
                        if item.value > 1 {
                            Text("\(item.value)").font(.caption2.weight(.semibold))
                        }
                    }
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(isMine ? Color.brand.opacity(0.25) : Color(.tertiarySystemFill), in: Capsule())
                    .overlay(Capsule().strokeBorder(isMine ? Color.brand : .clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .transition(.scale.combined(with: .opacity))
    }
}

struct AttachedPostView: View {
    let message: ChatMessage

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PhotoFrame(image: ImageCache.shared.image(for: "thumb-\(message.id ?? "")", data: message.postThumb))
                .frame(width: 150)
            if let topic = message.postTopic {
                TopicTag(title: topic, fontSize: 11)
                    .padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
