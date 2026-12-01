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
    @State private var path = NavigationPath()
    @FocusState private var focused: Bool

    private var isMyPost: Bool { post.authorId == session.uid }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if loading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if comments.isEmpty {
                    ContentUnavailableView("コメントはまだありません", systemImage: "message", description: Text("最初のコメントを書いてみましょう"))
                } else {
                    List(comments.filter { !session.isBlocked($0.authorId) }) { c in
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
                            Spacer(minLength: 4)
                            if canReplyByMessage(c) {
                                // 自分の投稿へのコメントには、メッセージで返信できる
                                Button {
                                    replyByMessage(c)
                                } label: {
                                    Label("返信", systemImage: "paperplane.fill")
                                        .font(.caption.weight(.bold))
                                        .labelStyle(.titleAndIcon)
                                }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .tint(Color.brand)
                                .accessibilityLabel("メッセージで返信")
                            }
                        }
                        .listRowSeparator(.hidden)
                        // 自分の投稿へのコメントには、メッセージで返信できる
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if canReplyByMessage(c) {
                                Button {
                                    replyByMessage(c)
                                } label: {
                                    Image(systemName: "paperplane.fill")
                                }
                                .tint(Color.brand)
                                .accessibilityLabel("メッセージで返信")
                            }
                        }
                        .contextMenu {
                            if canReplyByMessage(c) {
                                Button {
                                    replyByMessage(c)
                                } label: {
                                    Label("メッセージで返信", systemImage: "paperplane.fill")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .refreshable {
                guard let id = post.id else { return }
                comments = await PostService.comments(postId: id)
                await users.load(comments.map(\.authorId))
            }
            .navigationTitle("コメント")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                ComposerBar(text: $text, placeholder: "コメントを追加…", sending: sending, focus: $focused) {
                    send()
                }
            }
            .navigationDestination(for: ChatRoute.self) { route in
                ChatView(otherId: route.otherId, initialQuote: route.quote)
            }
            .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
            .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
            .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
            .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
        }
        .presentationDetents([.medium, .large])
        .task {
            guard let id = post.id else { return }
            comments = await PostService.comments(postId: id)
            loading = false
            await users.load(comments.map(\.authorId))
        }
    }

    private func canReplyByMessage(_ c: PostComment) -> Bool {
        isMyPost && c.authorId != session.uid
    }

    private func replyByMessage(_ c: PostComment) {
        Haptics.tap()
        let topic = post.topicTitle.map { "#\($0) へのコメント: " } ?? "コメント: "
        path.append(ChatRoute(otherId: c.authorId, quote: topic + String(c.text.prefix(50))))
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
                        PhotoFrame(image: ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.displayData))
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
                    ComposerBar(text: $message, placeholder: "メッセージを追加…", symbol: "paperplane.fill", sending: sending, allowEmpty: true) {
                        send()
                    }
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
    enum Mode { case today, pick }

    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    /// オーバースクロールから開いた時: +α をアニメーションで一覧に追加する
    var revealExtra = false
    var onPick: ((Topic) -> Void)? = nil

    @State private var revealed = false
    @State private var detent: PresentationDetent = .medium
    @State private var overscroll: CGFloat = 0
    private let extraThreshold: CGFloat = 40

    private var showsExtra: Bool {
        revealExtra ? revealed : (revealed || session.extraUnlocked)
    }

    /// 通常トピックを全部撮ったのに、まだ +α を開いていない
    private var canPullExtra: Bool { mode == .today && session.regularTopicsDone && !showsExtra }

    var body: some View {
        NavigationStack {
            List {
                if let today = session.today {
                    Section {
                        ForEach(today.topics) { topic in row(topic, isNew: false) }
                    } header: {
                        Text("今日のトピック")
                    } footer: {
                        Text("毎朝5時に新しいトピックが配られます")
                    }
                    if !session.challenges.isEmpty {
                        Section {
                            ForEach(session.challenges) { ch in
                                challengeRow(ch)
                            }
                        } header: {
                            Text("チャレンジ")
                        } footer: {
                            Text("期間中に何枚撮れるか挑戦しよう。1枚ごとに \(Difficulty.challenge.coinReward) コイン。")
                        }
                    }
                    // +α は通常トピックを全部撮って、一度見たあとだけ一覧に出る
                    if showsExtra {
                        Section {
                            ForEach(today.extra) { topic in
                                row(topic, isNew: revealExtra)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.9)),
                                        removal: .opacity
                                    ))
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Text("+α トピック")
                                Image(systemName: "sparkles")
                                    .symbolEffect(.bounce, value: revealed)
                            }
                        } footer: {
                            Text("今日のトピックをすべて撮ったあなたへ。見つけるのが難しい、とっておきのお題です。")
                        }
                    }
                    if canPullExtra {
                        Section {
                            VStack(spacing: 10) {
                                OverscrollIndicator(progress: overscroll / extraThreshold)
                                Text(overscroll >= extraThreshold ? "指を離して\n+αトピックを見る" : "さらにスクロールして\n+αトピックを見る")
                                    .font(.subheadline.weight(.semibold))
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(.secondary)
                                    .contentTransition(.opacity)
                                    .animation(.snappy, value: overscroll >= extraThreshold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .listRowBackground(Color.clear)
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
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                let maxOffset = geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height
                return geo.contentOffset.y - max(maxOffset, 0)
            } action: { _, value in
                overscroll = value
            }
            .onScrollPhaseChange { old, new in
                // 一番下で引っぱって離すと +α を出す
                if old == .interacting, new != .interacting, canPullExtra, overscroll >= extraThreshold {
                    Haptics.success()
                    detent = .large
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) { revealed = true }
                    Task { await session.markExtraSeen() }
                }
            }
            .task {
                guard revealExtra else { return }
                detent = .large
                try? await Task.sleep(for: .milliseconds(650))
                Haptics.success()
                withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) {
                    revealed = true
                }
                await session.markExtraSeen()
            }
            .navigationTitle("トピック")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
    }

    private func challengeRow(_ ch: Challenge) -> some View {
        let count = session.challengeCount(ch.id)
        return Button {
            Haptics.tap()
            if let onPick {
                onPick(ch.asTopic)
                dismiss()
            } else {
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    router.openCamera(topic: ch.asTopic)
                }
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        DifficultyBadge(difficulty: Difficulty.challenge.rawValue)
                        Text(ch.kindLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("〜\(ch.endDate.dropFirst(5).replacingOccurrences(of: "-", with: "/"))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text(ch.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    if let hint = ch.hint, !hint.isEmpty {
                        Text(hint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(spacing: 0) {
                    Text("\(count)")
                        .font(.title2.weight(.heavy))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("枚")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(count > 0 ? Color.brand : Color.secondary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(_ topic: Topic, isNew: Bool) -> some View {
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
                        if isNew {
                            Text("NEW")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(Color(.systemBackground))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.primary, in: Capsule())
                        }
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
                                    Circle().fill(Color.brand).frame(width: 8, height: 8)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .refreshable {
                for id in Set(session.notifications.map(\.fromId)) { await users.load(id, force: true) }
            }
            .navigationTitle("通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
            .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
            .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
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
    @State private var result: Bool?

    var body: some View {
        HStack(spacing: 12) {
            UserAvatar(id: request.from, size: 40)
            VStack(alignment: .leading) {
                UserName(id: request.from).font(.subheadline.weight(.semibold))
                UserName(id: request.from, handle: true).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let result {
                Label(result ? "承認しました" : "拒否しました", systemImage: result ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(result ? .green : .red)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button {
                    respond(accept: true)
                } label: {
                    Text("承認").font(.subheadline.weight(.bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(busy)

                Button {
                    respond(accept: false)
                } label: {
                    Text("拒否").font(.subheadline.weight(.bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(busy)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: result)
    }

    private func respond(accept: Bool) {
        guard let uid = session.uid else { return }
        busy = true
        Task {
            if accept {
                do {
                    try await FriendService.accept(request, me: uid)
                    Haptics.success()
                    result = true
                } catch {
                    busy = false
                    return
                }
            } else {
                await FriendService.decline(request)
                Haptics.tap()
                result = false
            }
            busy = false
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
