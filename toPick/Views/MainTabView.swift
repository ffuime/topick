import SwiftUI

enum AppTab: String, Hashable {
    case timeline, messages, account, camera
}

struct CameraRequest: Identifiable {
    let id = UUID()
    var topic: Topic?
    /// 撮影画面が広がり始める位置 (画面に対する割合)
    var origin: UnitPoint
}

@MainActor
@Observable
final class AppRouter {
    var cameraRequest: CameraRequest?
    /// トーク画面 (タブバーの上に重なり、次の画面へ進むように横から入ってくる)
    var chatRoute: ChatRoute?
    /// トーク画面の位置。0 = 表示中、1 = 右の画面外
    var chatHidden: CGFloat = 1

    func openChat(_ route: ChatRoute) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            chatRoute = route
            chatHidden = 1
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.smooth(duration: 0.4)) { chatHidden = 0 }
        }
    }

    func closeChat() {
        withAnimation(.smooth(duration: 0.32)) {
            chatHidden = 1
        } completion: {
            if self.chatHidden >= 1 { self.chatRoute = nil }
        }
    }
    /// 各タブのナビゲーション (空ならタブの最初の画面)
    var timelinePath = NavigationPath()
    var messagesPath = NavigationPath()
    var accountPath = NavigationPath()
    /// 上部のバーから開くシート
    var sheet: TabSheet?

    func isRoot(_ tab: AppTab) -> Bool {
        switch tab {
        case .timeline: timelinePath.isEmpty
        case .messages: messagesPath.isEmpty
        case .account: accountPath.isEmpty
        case .camera: false
        }
    }
    /// 選択中のタブがもう一度タップされた回数 (最上部へ戻る / 更新)
    var reselectCount: [AppTab: Int] = [:]

    func reselect(_ tab: AppTab) {
        reselectCount[tab, default: 0] += 1
    }

    /// タブバーのカメラボタンの位置
    static let tabCameraOrigin = UnitPoint(x: 0.88, y: 0.955)

    func openCamera(topic: Topic? = nil, origin: UnitPoint = UnitPoint(x: 0.5, y: 0.5)) {
        cameraRequest = CameraRequest(topic: topic, origin: origin)
    }
}

struct MainTabView: View {
    @Environment(SessionStore.self) private var session
    /// 最後に開いていたタブを保存
    @AppStorage("lastTab") private var selection: AppTab = .timeline
    @State private var router = AppRouter()
    @State private var showAccounts = false
    @State private var lastAccountTap: Date?

    /// マイページタブのダブルタップ (選択中にもう一度タップ) を検出するための Binding
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { new in
                if new == selection {
                    router.reselect(new)
                }
                if new == .account {
                    let now = Date()
                    if selection == .account, let last = lastAccountTap, now.timeIntervalSince(last) < 0.4 {
                        lastAccountTap = nil
                        session.switchToPrevious()
                        return
                    }
                    lastAccountTap = now
                }
                selection = new
            }
        )
    }

    var body: some View {
        @Bindable var router = router
        GeometryReader { geo in
            let width = geo.size.width
            let shown = router.chatRoute == nil ? 0 : 1 - router.chatHidden
            ZStack {
                // 下の画面 (タブバーごと) は標準のプッシュのように少し左へずれて暗くなる
                tabs
                    .overlay(alignment: .top) { TabTopBar(tab: selection) }
                    .offset(x: -width * 0.3 * shown)
                    .overlay {
                        Color.black.opacity(0.18 * shown)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                if let route = router.chatRoute {
                    ChatOverlay(route: route, width: width)
                        .id(route)
                        .offset(x: width * router.chatHidden)
                        .zIndex(1)
                }
            }
        }
        .fullScreenCover(item: $router.cameraRequest) { request in
            CameraScreen(initialTopic: request.topic, origin: request.origin)
                .presentationBackground(.clear)
        }
        .background {
            TabBarLongPress(title: "マイページ") { showAccounts = true }
                .frame(width: 0, height: 0)
        }
        .sheet(isPresented: $showAccounts) {
            AccountSwitcherSheet()
        }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .notifications: NotificationsView()
            case .topics: TopicsSheet(mode: .today)
            case .newMessage:
                NewMessageSheet { friend in
                    router.sheet = nil
                    router.openChat(ChatRoute(otherId: friend))
                }
            case .coins: CoinHistorySheet()
            case .friends: FriendsView()
            case .settings: SettingsView()
            }
        }
        .environment(router)
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            Tab(value: AppTab.timeline) {
                TimelineView().tabEntrance(selection == .timeline)
            } label: {
                Label {
                    Text("タイムライン")
                } icon: {
                    Image(systemName: selection == .timeline ? "rectangle.stack.fill" : "rectangle.stack")
                        .environment(\.symbolVariants, .none)
                }
            }

            Tab(value: AppTab.messages) {
                MessagesView().tabEntrance(selection == .messages)
            } label: {
                Label {
                    Text("メッセージ")
                } icon: {
                    Image(systemName: selection == .messages ? "paperplane.fill" : "paperplane")
                        .environment(\.symbolVariants, .none)
                }
            }
            .badge(session.unreadMessages)

            Tab(value: AppTab.account) {
                AccountView().tabEntrance(selection == .account)
            } label: {
                Label {
                    Text("マイページ")
                } icon: {
                    Image(uiImage: TabAvatar.image(for: session.me, selected: selection == .account))
                }
            }

            Tab(value: AppTab.camera, role: .search) {
                Color.clear
            } label: {
                Label("カメラ", systemImage: "camera")
            }
        }
        .onChange(of: selection) { old, new in
            if new == .camera {
                selection = old == .camera ? .timeline : old
                router.openCamera(origin: AppRouter.tabCameraOrigin)
            }
        }
    }
}

/// タブバーの上に重なるトーク画面。左端から右へスワイプで戻る
struct ChatOverlay: View {
    let route: ChatRoute
    let width: CGFloat
    @Environment(AppRouter.self) private var router
    @State private var path = NavigationPath()
    @State private var dragging = false

    var body: some View {
        NavigationStack(path: $path) {
            ChatView(otherId: route.otherId, initialQuote: route.quote)
                .navigationBarBackButtonHidden(true)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            router.closeChat()
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .accessibilityLabel("戻る")
                    }
                }
                .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
                .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
                .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
                .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
                .navigationDestination(for: ChatRoute.self) { ChatView(otherId: $0.otherId, initialQuote: $0.quote) }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .shadow(color: .black.opacity(router.chatHidden > 0 ? 0.22 : 0), radius: 16, x: -2)
        .simultaneousGesture(backSwipe)
    }

    private var backSwipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                guard path.isEmpty, dragging || value.startLocation.x < 30 else { return }
                dragging = true
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    router.chatHidden = min(max(value.translation.width / width, 0), 1)
                }
            }
            .onEnded { value in
                guard dragging else { return }
                dragging = false
                if router.chatHidden > 0.35 || value.predictedEndTranslation.width > width * 0.5 {
                    router.closeChat()
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) { router.chatHidden = 0 }
                }
            }
    }
}

/// タブバー用のアバター画像。選択時はアイコンから少し余白をあけたリングを描く
enum TabAvatar {
    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor
    static func image(for user: AppUser?, selected: Bool) -> UIImage {
        let key = "\(user?.id ?? "-")-\(user?.avatar?.count ?? 0)-\(user?.displayName ?? "")-\(selected)-\(UITraitCollection.current.userInterfaceStyle.rawValue)"
        if let hit = cache[key] { return hit }

        let size = CGSize(width: 30, height: 30)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let avatar = user?.avatar.flatMap { UIImage(data: $0) }
        let initial = String(user?.displayName.first ?? "?")

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let full = CGRect(origin: .zero, size: size)
            let inset: CGFloat = selected ? 4 : 3
            let avatarRect = full.insetBy(dx: inset, dy: inset)

            if selected {
                let ring = UIBezierPath(ovalIn: full.insetBy(dx: 0.9, dy: 0.9))
                ring.lineWidth = 1.8
                UIColor.label.setStroke()
                ring.stroke()
            }

            ctx.cgContext.saveGState()
            UIBezierPath(ovalIn: avatarRect).addClip()
            if let avatar {
                let s = max(avatarRect.width / avatar.size.width, avatarRect.height / avatar.size.height)
                let w = avatar.size.width * s, h = avatar.size.height * s
                avatar.draw(in: CGRect(x: avatarRect.midX - w / 2, y: avatarRect.midY - h / 2, width: w, height: h))
            } else {
                UIColor.systemGray4.setFill()
                UIRectFill(avatarRect)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 11, weight: .bold),
                    .foregroundColor: UIColor.label,
                ]
                let t = NSAttributedString(string: initial, attributes: attrs)
                let ts = t.size()
                t.draw(at: CGPoint(x: avatarRect.midX - ts.width / 2, y: avatarRect.midY - ts.height / 2))
            }
            ctx.cgContext.restoreGState()
        }.withRenderingMode(.alwaysOriginal)

        cache[key] = img
        return img
    }
}


/// タブを切り替えた時、ナビのガラスのボタンが浮かび上がり、中身がふわっと切り替わる
private struct TabEntrance: ViewModifier {
    let active: Bool
    @State private var shown = 1.0

    func body(content: Content) -> some View {
        content
            .opacity(0.25 + 0.75 * shown)
            .blur(radius: (1 - shown) * 3)
            .scaleEffect(0.985 + 0.015 * shown)
            .onChange(of: active) { _, now in
                guard now else { return }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { shown = 0 }
                withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { shown = 1 }
            }
    }
}

extension View {
    func tabEntrance(_ active: Bool) -> some View { modifier(TabEntrance(active: active)) }
}


enum TabSheet: String, Identifiable {
    case notifications, topics, newMessage, coins, friends, settings
    var id: String { rawValue }
}

/// 3つのタブで共通の上部バー。タブを切り替えると、ガラスのボタンが次のタブのボタンへ変形する
struct TabTopBar: View {
    let tab: AppTab
    @Environment(AppRouter.self) private var router
    @Environment(SessionStore.self) private var session
    @AppStorage("feedMode") private var mode: FeedMode = .all
    @Namespace private var glass

    private var atRoot: Bool { router.isRoot(tab) }

    var body: some View {
        GlassEffectContainer(spacing: 24) {
            HStack(spacing: 0) {
                if atRoot && tab == .timeline {
                    FeedModePicker(mode: $mode)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                }
                if atRoot && tab == .account {
                    Button {
                        router.sheet = .coins
                    } label: {
                        CoinLabel(count: session.me?.coins ?? 0, plain: true)
                            .fixedSize()
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("leading", in: glass)
                    .accessibilityHint("コインとショップを開く")
                }

                Spacer(minLength: 0)

                if atRoot {
                    trailing
                        .id(tab)
                        .transition(.blurReplace)
                        .padding(.horizontal, 4)
                        .frame(height: 44)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID("trailing", in: glass)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
        }
        .animation(.smooth(duration: 0.38), value: tab)
        .animation(.smooth(duration: 0.3), value: atRoot)
    }

    @ViewBuilder
    private var trailing: some View {
        HStack(spacing: 0) {
            switch tab {
            case .timeline:
                barButton("bell.fill", label: "通知") { router.sheet = .notifications }
                    .overlay(alignment: .topTrailing) {
                        if session.unreadNotifications > 0 {
                            Circle().fill(Color.brand)
                                .frame(width: 8, height: 8)
                                .offset(x: -10, y: 11)
                                .allowsHitTesting(false)
                        }
                    }
                barButton("doc.questionmark.fill", label: session.extraUnlocked ? "今日のトピック (+α 解放済み)" : "今日のトピック") { router.sheet = .topics }
                    .overlay(alignment: .topTrailing) {
                        if session.extraUnlocked {
                            Text("+α")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.brand, in: Capsule())
                                .fixedSize()
                                .offset(x: -1, y: 5)
                                .transition(.scale.combined(with: .opacity))
                                .allowsHitTesting(false)
                        }
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.6), value: session.extraUnlocked)
            case .messages:
                barButton("square.and.pencil", label: "新規メッセージ") { router.sheet = .newMessage }
            case .account:
                barButton("person.2.fill", label: "友だち") { router.sheet = .friends }
                    .overlay(alignment: .topTrailing) {
                        if !session.incomingRequests.isEmpty {
                            Circle().fill(.red)
                                .frame(width: 8, height: 8)
                                .offset(x: -8, y: 11)
                                .allowsHitTesting(false)
                        }
                    }
                barButton("gearshape.fill", label: "設定") { router.sheet = .settings }
            case .camera:
                EmptyView()
            }
        }
    }

    private func barButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
