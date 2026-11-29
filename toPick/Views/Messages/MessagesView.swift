import SwiftUI
import FirebaseFirestore

struct ChatRoute: Hashable {
    let otherId: String
}

struct MessagesView: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @State private var path = NavigationPath()
    @State private var showNew = false

    private var visible: [Conversation] {
        guard let uid = session.uid else { return [] }
        let list = session.conversations.filter { !$0.isHidden(for: uid) }
        return list.filter { $0.isPinned(by: uid) } + list.filter { !$0.isPinned(by: uid) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if visible.isEmpty {
                    ContentUnavailableView {
                        Label("メッセージはありません", systemImage: "paperplane")
                    } description: {
                        Text("投稿の紙飛行機ボタンから、友だちに写真を送ってみましょう")
                    } actions: {
                        Button("新規メッセージ") { showNew = true }
                            .buttonStyle(.glass)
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
                ChatView(otherId: route.otherId)
            }
            .navigationDestination(for: UserRoute.self) { route in
                ProfileView(uid: route.id)
            }
            .navigationDestination(for: PostRoute.self) { route in
                PostDetailView(postId: route.id)
            }
            .sheet(isPresented: $showNew) {
                NewMessageSheet { friend in
                    showNew = false
                    path.append(ChatRoute(otherId: friend))
                }
            }
        }
        .task(id: session.conversations.count) {
            guard let uid = session.uid else { return }
            await users.load(session.conversations.map { $0.other(than: uid) })
        }
    }

    @ViewBuilder
    private func row(_ conv: Conversation) -> some View {
        let uid = session.uid ?? ""
        let other = conv.other(than: uid)
        let unread = conv.unreadCount(for: uid)
        let pinned = conv.isPinned(by: uid)

        NavigationLink(value: ChatRoute(otherId: other)) {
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
                                .background(.blue, in: Capsule())
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                guard let id = conv.id else { return }
                Task { await ChatService.hide(cid: id, me: uid) }
            } label: {
                Label("リストから削除", systemImage: "minus.circle.fill")
            }
            .tint(.red)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if unread > 0 {
                Button {
                    guard let id = conv.id else { return }
                    Task { await ChatService.markRead(cid: id, me: uid) }
                } label: {
                    Label("既読にする", systemImage: "envelope.open.fill")
                }
                .tint(.blue)
            }
            Button {
                guard let id = conv.id else { return }
                Task { await ChatService.setPinned(cid: id, me: uid, pinned: !pinned) }
            } label: {
                Label(pinned ? "固定を解除" : "固定", systemImage: pinned ? "pin.slash.fill" : "pin.fill")
            }
            .tint(.orange)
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

    @State private var store = ChatStore()
    @State private var text = ""
    @State private var replyTo: ChatMessage?
    @State private var sending = false
    @FocusState private var focused: Bool

    private var cid: String { ChatService.conversationId(session.uid ?? "", otherId) }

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
                            showAvatar: !mine && next?.senderId != message.senderId,
                            onReply: { reply(to: message) },
                            onTapReply: {
                                if let rid = message.replyToId {
                                    withAnimation { proxy.scrollTo(rid, anchor: .center) }
                                }
                            }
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
        .toolbar(.hidden, for: .tabBar)
        .task {
            store.start(cid: cid)
            await ChatService.markRead(cid: cid, me: session.uid ?? "")
        }
        .onDisappear { store.stop() }
    }

    private var composer: some View {
        VStack(spacing: 6) {
            if let replyTo {
                HStack(spacing: 8) {
                    Rectangle().fill(Color.accentColor).frame(width: 3)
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
            HStack(alignment: .bottom, spacing: 8) {
                TextField("メッセージ", text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($focused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.headline)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 8)
    }

    private func reply(to message: ChatMessage) {
        Haptics.tap()
        withAnimation(.snappy) { replyTo = message }
        focused = true
    }

    private func send() {
        guard let uid = session.uid else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let reply = replyTo
        text = ""
        withAnimation(.snappy) { replyTo = nil }
        sending = true
        Task {
            do {
                try await ChatService.send(from: uid, to: otherId, text: body, replyTo: reply)
            } catch {
                text = body
            }
            sending = false
        }
    }
}

/// メッセージの吹き出し。右スワイプで返信
struct MessageRow: View {
    let message: ChatMessage
    let mine: Bool
    let showAvatar: Bool
    let onReply: () -> Void
    let onTapReply: () -> Void

    @State private var offset: CGFloat = 0
    @State private var triggered = false
    private let threshold: CGFloat = 56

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
                if let postId = message.postId {
                    NavigationLink(value: PostRoute(id: postId)) {
                        AttachedPostView(message: message)
                    }
                    .buttonStyle(.plain)
                }
                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.body)
                        .foregroundStyle(mine ? .white : .primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(mine ? Color.blue : Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .textSelection(.enabled)
                }
            }
            if !mine { Spacer(minLength: 56) }
        }
        .offset(x: offset)
        .background(alignment: .leading) {
            Image(systemName: "arrowshape.turn.up.left.circle.fill")
                .font(.title2)
                .foregroundStyle(triggered ? Color.accentColor : .secondary)
                .opacity(Double(min(offset / threshold, 1)))
                .scaleEffect(triggered ? 1.1 : 0.8)
                .padding(.leading, 4)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    let dx = value.translation.width
                    guard dx > 0, abs(dx) > abs(value.translation.height) * 1.4 else { return }
                    offset = min(dx * 0.6, threshold + 24)
                    let now = offset >= threshold
                    if now != triggered {
                        triggered = now
                        if now { Haptics.tap() }
                    }
                }
                .onEnded { _ in
                    if triggered { onReply() }
                    triggered = false
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { offset = 0 }
                }
        )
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
