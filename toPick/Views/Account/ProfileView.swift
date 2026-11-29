import SwiftUI
import FirebaseFirestore

struct AccountView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            ProfileView(uid: session.uid ?? "")
                .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
                .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
        }
    }
}

struct ProfileView: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    let uid: String

    @State private var posts: [Post] = []
    @State private var lastDoc: DocumentSnapshot?
    @State private var reachedEnd = false
    @State private var loading = false
    @State private var showEdit = false
    @State private var showFriends = false
    @State private var showSettings = false
    @State private var confirmUnfriend = false

    private var isMe: Bool { uid == session.uid }
    private var user: AppUser? { isMe ? session.me : users.users[uid] }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                if isMe { todayProgress }
                grid
            }
            .padding(.bottom, 40)
        }
        .navigationTitle(user.map { "@\($0.handle)" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isMe {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showFriends = true
                    } label: {
                        Image(systemName: "person.2.fill")
                            .overlay(alignment: .topTrailing) {
                                if !session.incomingRequests.isEmpty {
                                    Circle().fill(.red).frame(width: 8, height: 8).offset(x: 4, y: -3)
                                }
                            }
                    }
                    .accessibilityLabel("友だち")
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel("設定")
                }
            }
        }
        .navigationDestination(for: ChatRoute.self) { ChatView(otherId: $0.otherId) }
        .refreshable { await reload() }
        .task(id: uid) {
            if !isMe { await users.load(uid, force: true) }
            if posts.isEmpty { await reload() }
        }
        .onChange(of: session.feedVersion) {
            if isMe { Task { await reload() } }
        }
        .sheet(isPresented: $showEdit) { EditProfileView() }
        .sheet(isPresented: $showFriends) { FriendsView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .confirmationDialog("友だちを解除しますか？", isPresented: $confirmUnfriend, titleVisibility: .visible) {
            Button("解除", role: .destructive) {
                guard let me = session.uid else { return }
                Task {
                    try? await FriendService.remove(friend: uid, me: me)
                    await users.load(uid, force: true)
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 14) {
            AvatarView(user: user, size: 104)
                .padding(4)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                .padding(.top, 12)

            VStack(spacing: 3) {
                Text(user?.displayName ?? " ")
                    .font(.title2.weight(.bold))
                Text("@\(user?.handle ?? "")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let bio = user?.bio, !bio.isEmpty {
                    Text(bio)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                        .padding(.horizontal, 32)
                }
            }

            HStack(spacing: 0) {
                stat(value: "\(user?.postCount ?? 0)", label: "投稿")
                Divider().frame(height: 30)
                stat(value: "\(user?.friends.count ?? 0)", label: "友だち")
                Divider().frame(height: 30)
                stat(value: "\(currentStreak)", label: "連続日数", symbol: currentStreak > 0 ? "flame.fill" : nil)
            }
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .padding(.horizontal, 20)

            actionButtons
                .padding(.horizontal, 20)
        }
    }

    /// 前日以前に途切れていたら 0 とみなす
    private var currentStreak: Int {
        guard let u = user, let last = u.lastPostDate else { return 0 }
        if last == DayClock.topicDate() || last == DayClock.date(byAdding: -1) { return u.streak }
        return 0
    }

    private func stat(value: String, label: String, symbol: String? = nil) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                if let symbol {
                    Image(systemName: symbol).foregroundStyle(.orange)
                }
                Text(value)
            }
            .font(.title3.weight(.bold))
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var actionButtons: some View {
        if isMe {
            Button {
                showEdit = true
            } label: {
                Text("プロフィールを編集")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glass)
        } else if let me = session.uid {
            let isFriend = session.friends.contains(uid)
            let sent = session.outgoingRequests.contains { $0.to == uid }
            let received = session.incomingRequests.first { $0.from == uid }
            HStack(spacing: 10) {
                if isFriend {
                    Button {
                        confirmUnfriend = true
                    } label: {
                        Label("友だち", systemImage: "person.fill.checkmark")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                    NavigationLink(value: ChatRoute(otherId: uid)) {
                        Label("メッセージ", systemImage: "paperplane.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.primaryFill)
                } else if let received {
                    Button {
                        Task { try? await FriendService.accept(received, me: me) }
                    } label: {
                        Label("申請を承認", systemImage: "person.fill.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.primaryFill)
                } else if sent {
                    Button {
                        Task { await FriendService.cancelRequest(from: me, to: uid) }
                    } label: {
                        Label("申請済み (取り消す)", systemImage: "clock")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                } else {
                    Button {
                        Task { try? await FriendService.sendRequest(from: me, to: uid) }
                    } label: {
                        Label("友だち申請", systemImage: "person.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.primaryFill)
                }
            }
        }
    }

    // MARK: - Today

    private var todayProgress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日のトピック")
                    .font(.headline)
                Spacer()
                Text(session.topicDate.replacingOccurrences(of: "-", with: "/"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if session.today != nil {
                let topics = session.visibleTopics
                HStack(spacing: 8) {
                    ForEach(topics) { topic in
                        let done = session.me?.doneTopicIds.contains(topic.id) ?? false
                        VStack(spacing: 5) {
                            ZStack {
                                Circle()
                                    .fill(done ? Color.primary : Color.clear)
                                Circle()
                                    .strokeBorder(Color.primary.opacity(done ? 0 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: topic.difficulty >= 4 ? [3, 3] : []))
                                Image(systemName: done ? "checkmark" : "camera")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(done ? Color(.systemBackground) : .secondary)
                            }
                            .frame(width: 38, height: 38)
                            DifficultyBadge(difficulty: topic.difficulty)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("\(topic.title) \(done ? "達成" : "未達成")")
                    }
                }
                let doneCount = topics.filter { session.me?.doneTopicIds.contains($0.id) ?? false }.count
                Text(progressMessage(done: doneCount, total: topics.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("トピックを準備中です")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(.horizontal, 20)
    }

    private func progressMessage(done: Int, total: Int) -> String {
        if done < total { return "\(total)題中 \(done)題 達成" }
        if session.extraUnlocked { return "コンプリート！+αトピックまで全部撮影しました 🎉" }
        return "コンプリート！タイムラインのいちばん下で、ごほうびが待っています ✨"
    }

    // MARK: - Grid

    private var grid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("投稿")
                .font(.headline)
                .padding(.horizontal, 20)
            if posts.isEmpty && reachedEnd {
                Text(isMe ? "まだ投稿がありません。カメラからトピックを撮影してみましょう。" : "まだ投稿がありません。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(posts) { post in
                    NavigationLink(value: PostRoute(id: post.id ?? "")) {
                        PhotoFrame(image: ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.image))
                            .overlay(alignment: .bottomLeading) {
                                if let t = post.topicTitle {
                                    Text("#\(t)")
                                        .font(.system(size: 9, weight: .heavy))
                                        .foregroundStyle(.black)
                                        .lineLimit(1)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(.white)
                                        .rotationEffect(.degrees(-3))
                                        .padding(6)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if post.id == posts.last?.id { Task { await loadMore() } }
                    }
                }
            }
            .padding(.horizontal, 10)
            if loading { ProgressView().frame(maxWidth: .infinity).padding() }
        }
    }

    private func reload() async {
        lastDoc = nil
        reachedEnd = false
        posts = []
        await loadMore()
    }

    private func loadMore() async {
        guard !loading, !reachedEnd, !uid.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            let (page, last) = try await PostService.userPosts(uid, after: lastDoc)
            posts += page
            lastDoc = last ?? lastDoc
            if page.count < 12 { reachedEnd = true }
        } catch {
            reachedEnd = true
        }
    }
}
