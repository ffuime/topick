import SwiftUI

// MARK: - Comments

struct CommentsSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @Binding var post: Post
    @State private var comments: [PostComment] = []
    @State private var loading = true
    @State private var text = ""
    @State private var sending = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if comments.isEmpty {
                    ContentUnavailableView("コメントはまだありません", systemImage: "message", description: Text("最初のコメントを書いてみましょう"))
                } else {
                    List(comments) { c in
                        HStack(alignment: .top, spacing: 10) {
                            UserAvatar(id: c.authorId, size: 34)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    UserName(id: c.authorId).font(.subheadline.weight(.semibold))
                                    Text(DayClock.relative(c.createdAt))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text(c.text)
                                    .font(.body)
                            }
                        }
                        .listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("コメント")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    TextField("コメントを追加…", text: $text, axis: .vertical)
                        .lineLimit(1...4)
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
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            guard let id = post.id else { return }
            comments = await PostService.comments(postId: id)
            loading = false
            await users.load(comments.map(\.authorId))
        }
    }

    private func send() {
        guard let uid = session.uid else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        sending = true
        Task {
            if let c = try? await PostService.addComment(post: post, text: body, uid: uid) {
                comments.append(c)
                post.commentCount += 1
                text = ""
            }
            sending = false
        }
    }
}

// MARK: - Send to friends

struct SendPostSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let post: Post
    @State private var selection: Set<String> = []
    @State private var message = ""
    @State private var sending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(spacing: 12) {
                        PhotoFrame(image: ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.image))
                            .frame(width: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            if let t = post.topicTitle {
                                Text("#\(t)").font(.headline)
                            }
                            Text("この写真を添付して送信")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    FriendGrid(selection: $selection)
                }
                .padding()
            }
            .navigationTitle("送信")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !selection.isEmpty {
                    HStack(spacing: 8) {
                        TextField("メッセージを追加…", text: $message, axis: .vertical)
                            .lineLimit(1...4)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .glassEffect(.regular, in: .rect(cornerRadius: 20))
                        Button {
                            send()
                        } label: {
                            Image(systemName: "paperplane.fill")
                                .font(.headline)
                                .frame(width: 40, height: 40)
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.circle)
                        .disabled(sending)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.smooth, value: selection.isEmpty)
            .alert("送信できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func send() {
        guard let uid = session.uid else { return }
        sending = true
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                for friend in selection {
                    try await ChatService.send(from: uid, to: friend, text: text, post: post)
                }
                Haptics.success()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            sending = false
        }
    }
}

// MARK: - Topics

struct TopicsSheet: View {
    enum Mode { case today, extra, pick }

    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    var onPick: ((Topic) -> Void)? = nil

    var body: some View {
        NavigationStack {
            List {
                if let today = session.today {
                    if mode != .extra {
                        Section {
                            ForEach(today.topics) { topic in row(topic) }
                        } header: {
                            Text("今日のトピック")
                        } footer: {
                            Text("毎朝5時に新しいトピックが配られます")
                        }
                    }
                    if mode != .today {
                        Section {
                            ForEach(today.extra) { topic in row(topic) }
                        } header: {
                            Text("+α トピック")
                        } footer: {
                            if mode == .extra {
                                Text("見つけるのが難しい、とっておきのお題です。")
                            }
                        }
                    }
                } else {
                    ContentUnavailableView(
                        session.topicsLoaded ? "今日のトピックを準備中" : "読み込み中…",
                        systemImage: "doc.questionmark",
                        description: Text("少し時間をおいて開き直してください")
                    )
                }
            }
            .navigationTitle(mode == .extra ? "+α トピック" : "トピック")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ topic: Topic) -> some View {
        let done = session.me?.doneTopicIds.contains(topic.id) ?? false
        return Button {
            Haptics.tap()
            if let onPick {
                onPick(topic)
                dismiss()
            } else {
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    router.openCamera(topic: topic)
                }
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        DifficultyBadge(difficulty: topic.difficulty)
                        Text(topic.level.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(topic.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    if let hint = topic.hint, !hint.isEmpty {
                        Text(hint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : (onPick == nil ? "camera.fill" : "chevron.right"))
                    .foregroundStyle(done ? Color.green : Color.secondary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Notifications

struct NotificationsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !session.incomingRequests.isEmpty {
                    Section("友だち申請") {
                        ForEach(session.incomingRequests) { req in
                            FriendRequestRow(request: req)
                        }
                    }
                }
                Section {
                    if session.notifications.isEmpty {
                        Text("通知はまだありません")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(session.notifications) { n in
                        Button {
                            if let pid = n.postId {
                                path.append(PostRoute(id: pid))
                            } else {
                                path.append(UserRoute(id: n.fromId))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                UserAvatar(id: n.fromId, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    (Text(users.users[n.fromId]?.displayName ?? "…").bold() + Text(" ") + Text(n.text))
                                        .font(.subheadline)
                                        .lineLimit(2)
                                    Text(DayClock.relative(n.createdAt))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !n.read {
                                    Circle().fill(.blue).frame(width: 8, height: 8)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
            .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
        }
        .task {
            await users.load(session.notifications.map(\.fromId))
            try? await Task.sleep(for: .seconds(1.5))
            if let uid = session.uid {
                await NotificationService.markAllRead(uid: uid, items: session.notifications)
            }
        }
    }
}

struct FriendRequestRow: View {
    @Environment(SessionStore.self) private var session
    let request: FriendRequest
    @State private var busy = false

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: UserRoute(id: request.from)) {
                HStack(spacing: 12) {
                    UserAvatar(id: request.from, size: 40)
                    VStack(alignment: .leading) {
                        UserName(id: request.from).font(.subheadline.weight(.semibold))
                        UserName(id: request.from, handle: true).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button("承認") {
                guard let uid = session.uid else { return }
                busy = true
                Task {
                    try? await FriendService.accept(request, me: uid)
                    busy = false
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)
            Button {
                Task { await FriendService.decline(request) }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.bordered)
            .disabled(busy)
        }
    }
}

// MARK: - Post detail

struct PostDetailView: View {
    let postId: String
    @State private var post: Post?
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            if let binding = Binding($post) {
                PostCard(post: binding) { dismiss() }
                    .padding(.top, 8)
            } else if loaded {
                ContentUnavailableView("投稿が見つかりません", systemImage: "photo")
                    .padding(.top, 80)
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        .navigationTitle(post?.topicTitle.map { "#\($0)" } ?? "投稿")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            post = await PostService.fetch(postId)
            loaded = true
        }
    }
}
