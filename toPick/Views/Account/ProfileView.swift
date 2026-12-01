import SwiftUI
import FirebaseFirestore

struct AccountView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            ProfileView(uid: session.uid ?? "")
                .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
                .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
                .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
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
    @State private var showOthersFriends = false
    @State private var showCoins = false
    @State private var confirmBlock = false
    @State private var showCalendar = false
    @State private var showNotifications = false
    @State private var showQR = false

    private var isMe: Bool { uid == session.uid }
    @Environment(\.colorScheme) private var scheme
    /// 上部の文字色: 暗い背景テーマ (オーロラ・星空・写真) は白、それ以外は外観モードに合わせる
    private var heroScheme: ColorScheme {
        (ProfileTheme.from(user?.backdrop)?.isDark ?? false) ? .dark : scheme
    }
    private var user: AppUser? { isMe ? session.me : users.users[uid] }

    @Namespace private var avatarNS
    @State private var showAvatar = false
    @State private var showTopics = false
    @State private var scrollOffset: CGFloat = 0
    @Environment(AppRouter.self) private var router
    @State private var showFriendList = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 22) {
                    Color.clear.frame(height: 0).id("profileTop")
                    hero
                    grid
                }
                .padding(.bottom, 40)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top
            } action: { _, value in
                scrollOffset = value
            }
            .onChange(of: router.reselectCount[.account] ?? 0) {
                guard isMe else { return }
                if scrollOffset > 4 {
                    withAnimation(.smooth) { proxy.scrollTo("profileTop", anchor: .top) }
                } else {
                    Task { await reload() }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectHidden(true, for: .top)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isMe {
                // 所持コインは左上に
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showCoins = true
                    } label: {
                        CoinLabel(count: user?.coins ?? 0, plain: true)
                            .fixedSize()
                            .padding(.horizontal, 6)
                    }
                    .accessibilityHint("コインの獲得履歴を開く")
                }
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
                        showNotifications = true
                    } label: {
                        Image(systemName: "bell.fill")
                            .overlay(alignment: .topTrailing) {
                                if session.unreadNotifications > 0 {
                                    Circle().fill(Color.brand).frame(width: 8, height: 8).offset(x: 3, y: -2)
                                }
                            }
                    }
                    .accessibilityLabel("通知")
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel("設定")
                }
            } else if session.uid != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        let muted = (session.me?.muted ?? []).contains(uid)
                        Button {
                            guard let me = session.uid else { return }
                            Haptics.tap()
                            Task { try? await FriendService.setMuted(uid, !muted, me: me) }
                        } label: {
                            Label(muted ? "ミュートを解除" : "ミュート", systemImage: muted ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        }
                        if blockedByMe {
                            Button {
                                guard let me = session.uid else { return }
                                Task { try? await FriendService.unblock(uid, me: me) }
                            } label: {
                                Label("ブロックを解除", systemImage: "hand.raised.slash.fill")
                            }
                        } else {
                            Button(role: .destructive) {
                                confirmBlock = true
                            } label: {
                                Label("ブロック", systemImage: "hand.raised.fill")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("その他")
                }
            }
        }
        .alert("@\(user?.handle ?? "") をブロックしますか？", isPresented: $confirmBlock) {
            Button("ブロック", role: .destructive) {
                guard let me = session.uid else { return }
                Haptics.tap()
                let isFriend = session.friends.contains(uid)
                Task { try? await FriendService.block(uid, me: me, isFriend: isFriend) }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("友だちは解除され、お互いの投稿が見えなくなります。メッセージや友だち申請も届かなくなります。相手には知らされません。")
        }
        .navigationDestination(for: ChatRoute.self) { ChatView(otherId: $0.otherId, initialQuote: $0.quote) }
        .refreshable { await reload() }
        .task(id: uid) {
            if !isMe { await users.load(uid, force: true) }
            if posts.isEmpty { await reload() }
            // 削除済みの投稿を数えないよう、自分の投稿数は実数で直す
            if isMe { await PostService.recountMyPosts(uid: uid) }
        }
        .sheet(isPresented: $showTopics) { TopicsSheet(mode: .today) }
        .onChange(of: session.feedVersion) {
            if isMe { Task { await reload() } }
        }
        .sheet(isPresented: $showEdit) { EditProfileView() }
        .sheet(isPresented: $showFriends) { FriendsView() }
        .sheet(isPresented: $showFriendList) { FriendsView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showCoins) { CoinHistorySheet() }
        .sheet(isPresented: $showNotifications) { NotificationsView() }
        .sheet(isPresented: $showQR) { ProfileQRSheet() }
        .navigationDestination(isPresented: $showOthersFriends) {
            UserFriendsList(ids: user?.friends ?? [], name: user?.displayName ?? "")
        }
        .fullScreenCover(isPresented: $showAvatar) {
            AvatarFullscreen(user: user)
                .navigationTransition(.zoom(sourceID: "avatar-\(uid)", in: avatarNS))
        }
        .alert("友だちを解除しますか？", isPresented: $confirmUnfriend) {
            Button("解除", role: .destructive) {
                guard let me = session.uid else { return }
                Task {
                    try? await FriendService.remove(friend: uid, me: me)
                    await users.load(uid, force: true)
                }
            }
            Button("キャンセル", role: .cancel) {}
        }
    }

    // MARK: - Hero (アイコンをぼかした背景の上部エリア)

    private var hero: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    if user?.avatar != nil {
                        Haptics.tap()
                        showAvatar = true
                    }
                } label: {
                    AvatarView(user: user, size: 96)
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                }
                .buttonStyle(.plain)
                .matchedTransitionSource(id: "avatar-\(uid)", in: avatarNS)
                .accessibilityLabel("アイコンを拡大")

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(user?.displayName ?? " ")
                            .font(.title.weight(.heavy))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if user?.privateAccount == true {
                            Image(systemName: "lock.fill")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("非公開アカウント")
                        }
                        StreakLabel(count: currentStreak)
                    }
                    Text("@\(user?.handle ?? "")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let bio = user?.bio, !bio.isEmpty {
                        Text(bio)
                            .font(.subheadline)
                            .padding(.top, 4)
                    }
                }

                // 横に収まらない時はボタンを次の行へ
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) {
                        stats
                        Spacer(minLength: 8)
                        actionButtons
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        stats
                        HStack {
                            Spacer(minLength: 0)
                            actionButtons
                        }
                    }
                }
            }
            .environment(\.colorScheme, heroScheme)

            if isMe { todayProgress }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(alignment: .top) {
            // どれだけ下へ引っぱっても端が見えないよう、上へ大きくはみ出させる
            ProfileBackdrop(user: user)
                .padding(.top, -1600)
                .allowsHitTesting(false)
        }
    }

    private var stats: some View {
        HStack(spacing: 14) {
            statText("投稿", user?.postCount ?? 0)
            if lockedForMe {
                statText("友だち", user?.friends.count ?? 0)
            } else {
                Button {
                    if isMe { showFriendList = true } else { showOthersFriends = true }
                } label: {
                    statText("友だち", user?.friends.count ?? 0)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("友だちの一覧を開く")
            }
        }
        .fixedSize()
    }

    /// 前日以前に途切れていたら 0 とみなす (ストリーク保護を考慮)
    private var currentStreak: Int { user?.currentStreak ?? 0 }

    private var blockedByMe: Bool { (session.me?.blocked ?? []).contains(uid) }

    private func statText(_ label: String, _ value: Int) -> some View {
        HStack(spacing: 5) {
            Text(label).foregroundStyle(.secondary)
            Text("\(value)").fontWeight(.bold).monospacedDigit()
        }
        .font(.subheadline)
    }

    private var shareText: String {
        "topick で @\(user?.handle ?? "") を見つけてね！"
    }

    @ViewBuilder
    private var actionButtons: some View {
        if isMe {
            HStack(spacing: 8) {
                Button {
                    showEdit = true
                } label: {
                    Label("編集", systemImage: "pencil")
                }
                .buttonStyle(.glass)
                Button {
                    showQR = true
                } label: {
                    Label("共有", systemImage: "qrcode")
                }
                .buttonStyle(.glass)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
        } else if session.isBlocked(uid) {
            if blockedByMe {
                Label("ブロック中", systemImage: "hand.raised.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        } else if let me = session.uid {
            let isFriend = session.friends.contains(uid)
            let sent = session.outgoingRequests.contains { $0.to == uid }
            let received = session.incomingRequests.first { $0.from == uid }
            HStack(spacing: 8) {
                if isFriend {
                    Button {
                        confirmUnfriend = true
                    } label: {
                        Label("友だち", systemImage: "person.fill.checkmark")
                    }
                    .buttonStyle(.glass)
                    Button {
                        router.openChat(ChatRoute(otherId: uid))
                    } label: {
                        Image(systemName: "paperplane.fill")
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("メッセージ")
                } else if let received {
                    Button {
                        Task { try? await FriendService.accept(received, me: me) }
                    } label: {
                        Label("承認", systemImage: "person.fill.badge.plus")
                    }
                    .buttonStyle(.glass)
                } else if sent {
                    Button {
                        Task { await FriendService.cancelRequest(from: me, to: uid) }
                    } label: {
                        Label("申請済み", systemImage: "clock")
                    }
                    .buttonStyle(.glass)
                } else {
                    Button {
                        Haptics.success()
                        Task { try? await FriendService.sendRequest(from: me, to: uid) }
                    } label: {
                        Label("申請", systemImage: "person.badge.plus")
                    }
                    .buttonStyle(.glass)
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .animation(.spring(response: 0.45, dampingFraction: 0.6), value: session.outgoingRequests.contains { $0.to == uid })
            .animation(.spring(response: 0.45, dampingFraction: 0.6), value: session.friends.contains(uid))
        }
    }

    // MARK: - Today

    private var todayProgress: some View {
        Button {
            showTopics = true
        } label: {
            todayProgressContent
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("今日のトピックを開く")
    }

    private var todayProgressContent: some View {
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
    }

    private func progressMessage(done: Int, total: Int) -> String {
        if done < total { return "\(total)題中 \(done)題 達成" }
        if session.extraUnlocked { return "コンプリート！+αトピックまで全部撮影しました 🎉" }
        return "コンプリート！タイムラインのいちばん下で、ごほうびが待っています ✨"
    }

    // MARK: - Grid

    private var grid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(showCalendar ? "カレンダー" : "投稿")
                    .font(.headline)
                    .contentTransition(.opacity)
                Spacer()
                if isMe {
                    Picker("表示", selection: $showCalendar.animation(.smooth)) {
                        Image(systemName: "square.grid.3x3.fill").tag(false)
                        Image(systemName: "calendar").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                    .accessibilityLabel("投稿とカレンダーの切り替え")
                }
            }
            .padding(.horizontal, 20)
            if isMe && showCalendar {
                MemoryCalendar(uid: uid)
            } else if session.isBlocked(uid) && !isMe {
                VStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .font(.title2)
                    Text(blockedByMe ? "ブロックしています" : "このユーザーの投稿は表示できません")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else if lockedForMe {
                VStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(.title2)
                    Text("非公開アカウントです")
                        .font(.subheadline.weight(.semibold))
                    Text("友だちになると投稿を見られます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else if posts.isEmpty && reachedEnd {
                Text(isMe ? "まだ投稿がありません。カメラからトピックを撮影してみましょう。" : "まだ投稿がありません。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            }
            if !(isMe && showCalendar) && !session.isBlocked(uid) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(posts) { post in
                    NavigationLink(value: PostListRoute(posts: posts, startId: post.stableId, title: user?.displayName ?? "投稿")) {
                        PhotoFrame(image: ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.displayData))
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
    }

    private func reload() async {
        lastDoc = nil
        reachedEnd = false
        posts = []
        await loadMore()
    }

    /// 非公開アカウントで、自分が友だちでない
    private var lockedForMe: Bool {
        !isMe && (user?.privateAccount ?? false) && !session.friends.contains(uid)
    }

    private func loadMore() async {
        guard !loading, !reachedEnd, !uid.isEmpty, let viewer = session.uid else { return }
        if lockedForMe {
            posts = []
            reachedEnd = true
            return
        }
        loading = true
        defer { loading = false }
        do {
            let (page, last) = try await PostService.userPosts(uid, viewer: viewer, isFriend: session.friends.contains(uid), after: lastDoc)
            posts += page
            lastDoc = last ?? lastDoc
            if page.count < 12 { reachedEnd = true }
        } catch {
            reachedEnd = true
        }
    }
}

/// 名前の横に付く連続日数ラベル
struct StreakLabel: View {
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill")
            Text("\(count)")
                .monospacedDigit()
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(count > 0 ? Color.orange : Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((count > 0 ? Color.orange : Color.secondary).opacity(0.2), in: Capsule())
        .accessibilityLabel("連続 \(count) 日")
    }
}

/// マイページ上部の背景: アイコンを暗くぼかし、下に向かって背景色へ溶かす
struct ProfileBackdrop: View {
    let user: AppUser?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if let theme = ProfileTheme.from(user?.backdrop) {
                ProfileThemeView(theme: theme, user: user)
            } else if let id = user?.id,
               let img = ImageCache.shared.image(for: "avatar-\(id)-\(user?.avatar?.count ?? 0)", data: user?.avatar) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 46, opaque: true)
                    // ライトモードは白く明るく (文字は黒)、ダークモードは暗く (文字は白)
                    .overlay(scheme == .dark ? Color.black.opacity(0.45) : Color.white.opacity(0.55))
            } else if scheme == .dark {
                LinearGradient(colors: [Color(white: 0.28), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                LinearGradient(colors: [Color(white: 0.93), Color(white: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipped()
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.6),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

/// アイコンの全画面表示
struct AvatarFullscreen: View {
    let user: AppUser?
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var showEdit = false
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let data = user?.avatar, let img = UIImage(data: data) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .clipShape(Circle())
                    .padding(16)
                    .scaleEffect(scale)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                scale = min(max(lastScale * value.magnification, 1), 4)
                            }
                            .onEnded { _ in
                                lastScale = scale
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.smooth) {
                            scale = scale > 1.01 ? 1 : 2
                            lastScale = scale
                        }
                    }
            }
        }
        .overlay(alignment: .topLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(16)
            .accessibilityLabel("閉じる")
        }
        .overlay(alignment: .topTrailing) {
            if let user, user.uid == session.uid {
                Button {
                    showEdit = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .padding(16)
                .accessibilityLabel("プロフィールを編集")
            }
        }
        .sheet(isPresented: $showEdit) { EditProfileView() }
        .overlay(alignment: .bottom) {
            if let user {
                VStack(spacing: 2) {
                    Text(user.displayName).font(.headline)
                    Text("@\(user.handle)").font(.subheadline).foregroundStyle(.secondary)
                }
                .foregroundStyle(.white)
                .padding(.bottom, 40)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// 所持コインのラベル
struct CoinLabel: View {
    let count: Int
    /// ナビゲーションバー用 (背景なし)
    var plain = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "dollarsign.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .orange)
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text("枚")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, plain ? 0 : 8)
        .padding(.vertical, plain ? 0 : 3)
        .background(plain ? Color.clear : Color.yellow.opacity(0.2), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("コイン \(count) 枚")
    }
}

/// コイン: 枚数 → 獲得履歴へのリンク → ショップ
struct CoinHistorySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ShopView(embedded: true)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("閉じる", systemImage: "xmark") { dismiss() }
                    }
                }
        }
    }
}

/// コインの獲得・使用の履歴
struct CoinHistoryView: View {
    @Environment(SessionStore.self) private var session
    @State private var records: [CoinRecord] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List {
            if !loaded {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else if records.isEmpty {
                Text("まだ履歴がありません").foregroundStyle(.secondary)
            }
            ForEach(records) { r in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.reason)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(r.createdAt.formatted(.dateTime.month().day().hour().minute()))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    // 使った時はマイナスだけを出す (+-20 にならないように)
                    Text(r.amount > 0 ? "+\(r.amount)" : "\(r.amount)")
                        .font(.headline.weight(.heavy))
                        .monospacedDigit()
                        .foregroundStyle(r.amount > 0 ? Color.orange : Color.secondary)
                }
            }
        }
        .refreshable { await load() }
        .navigationTitle("獲得履歴")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard let uid = session.uid else { return }
        do {
            records = try await PostService.coinHistory(uid: uid)
            error = nil
        } catch {
            self.error = "履歴を読み込めませんでした"
        }
        loaded = true
    }
}

/// 他の人の友だち一覧
struct UserFriendsList: View {
    let ids: [String]
    let name: String
    @Environment(UserCache.self) private var users

    var body: some View {
        List {
            if ids.isEmpty {
                Text("まだ友だちがいません").foregroundStyle(.secondary)
            }
            ForEach(ids, id: \.self) { id in
                NavigationLink(value: UserRoute(id: id)) {
                    HStack(spacing: 12) {
                        UserAvatar(id: id, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            UserName(id: id).font(.body.weight(.semibold))
                            UserName(id: id, handle: true).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(name.isEmpty ? "友だち" : "\(name) の友だち")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { for id in ids { await users.load(id, force: true) } }
        .task { await users.load(ids) }
    }
}
