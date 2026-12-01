import SwiftUI

struct TimelineView: View {
    @Environment(SessionStore.self) private var session
    /// 最後に開いていた「すべて / 友だち」を保存
    @AppStorage("feedMode") private var mode: FeedMode = .all
    @State private var showTopics = false
    @State private var showNotifications = false
    @State private var showExtra = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                // 「すべて / 友だち」は横スワイプでも切り替えられる
                TabView(selection: $mode) {
                    ForEach(FeedMode.allCases) { m in
                        FeedPage(
                            mode: m,
                            isActive: mode == m,
                            insets: geo.safeAreaInsets,
                            onOpenExtra: { showExtra = true }
                        )
                        .tag(m)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    FeedModePicker(mode: $mode)
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showNotifications = true
                    } label: {
                        Image(systemName: "bell.fill")
                            .overlay(alignment: .topTrailing) {
                                if session.unreadNotifications > 0 {
                                    Circle().fill(Color.brand)
                                        .frame(width: 8, height: 8)
                                        .offset(x: 3, y: -2)
                                }
                            }
                    }
                    .accessibilityLabel("通知")

                    Button {
                        showTopics = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.questionmark.fill")
                            if session.extraUnlocked {
                                Text("+α")
                                    .font(.system(size: 11, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.brand, in: Capsule())
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: session.extraUnlocked)
                    }
                    .accessibilityLabel(session.extraUnlocked ? "今日のトピック (+α 解放済み)" : "今日のトピック")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .tabBar)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UserRoute.self) { route in
                ProfileView(uid: route.id)
            }
            .navigationDestination(for: PostRoute.self) { route in
                PostDetailView(postId: route.id)
            }
            .navigationDestination(for: ChatRoute.self) { route in
                ChatView(otherId: route.otherId, initialQuote: route.quote)
            }
            .sheet(isPresented: $showTopics) {
                TopicsSheet(mode: .today)
            }
            .sheet(isPresented: $showExtra) {
                TopicsSheet(mode: .today, revealExtra: true)
            }
            .sheet(isPresented: $showNotifications) {
                NotificationsView()
            }
        }
    }
}

/// 1つのフィード (すべて or 友だち)
struct FeedPage: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    let mode: FeedMode
    let isActive: Bool
    /// ナビゲーションバー・タブバーの分。スクロール内容はバーの下まで広げつつ、この分だけ余白を取る
    let insets: EdgeInsets
    let onOpenExtra: () -> Void

    @State private var feed: FeedStore
    @State private var overscroll: CGFloat = 0
    @State private var offset: CGFloat = 0
    @State private var refreshing = false

    /// 指を離した時にこれ以上引っぱっていれば +αトピックを開く
    private let extraThreshold: CGFloat = 40

    init(mode: FeedMode, isActive: Bool, insets: EdgeInsets, onOpenExtra: @escaping () -> Void) {
        self.mode = mode
        self.isActive = isActive
        self.insets = insets
        self.onOpenExtra = onOpenExtra
        _feed = State(initialValue: FeedStore(mode: mode))
    }

    private var canOpenExtra: Bool { feed.reachedEnd && session.regularTopicsDone }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    Color.clear.frame(height: 0).id("top")

                    if refreshing {
                        ProgressView()
                            .padding(.top, 4)
                            .transition(.opacity.combined(with: .scale))
                    }

                    LazyVStack(spacing: 18) {
                        ForEach($feed.posts) { $post in
                            PostCard(post: $post) {
                                feed.remove(post.id)
                            }
                            .onAppear {
                                if post.id == feed.posts.last?.id {
                                    Task { await feed.loadMore(session: session) }
                                }
                            }
                        }
                    }

                    footer
                }
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
            .contentMargins(.top, insets.top, for: .scrollContent)
            .contentMargins(.bottom, insets.bottom, for: .scrollContent)
            .scrollEdgeEffectHidden(true, for: [.top, .bottom])
            .ignoresSafeArea()
            .refreshable { await feed.reload(session: session) }
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top
            } action: { _, value in
                offset = value
            }
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                let maxOffset = geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height
                return geo.contentOffset.y - max(maxOffset, 0)
            } action: { _, value in
                overscroll = value
            }
            .onScrollPhaseChange { old, new in
                // 引っぱって離した時に開く
                if old == .interacting, new != .interacting, canOpenExtra, overscroll >= extraThreshold {
                    Haptics.success()
                    onOpenExtra()
                }
            }
            .onChange(of: router.reselectCount[.timeline] ?? 0) {
                // 選択中のタブをもう一度タップ: 最上部へ。最上部なら更新
                guard isActive else { return }
                if offset > 4 {
                    withAnimation(.smooth) { proxy.scrollTo("top", anchor: .top) }
                } else {
                    Task {
                        withAnimation(.smooth) { refreshing = true }
                        await feed.reload(session: session)
                        withAnimation(.smooth) { refreshing = false }
                    }
                }
            }
        }
        .task {
            if feed.posts.isEmpty { await feed.reload(session: session) }
        }
        .onChange(of: session.feedVersion) {
            Task { await feed.reload(session: session) }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let error = feed.errorMessage, feed.posts.isEmpty {
            ContentUnavailableView("読み込めませんでした", systemImage: "wifi.exclamationmark", description: Text(error))
                .padding(.vertical, 40)
        } else if !feed.reachedEnd {
            ProgressView()
                .padding(.vertical, 60)
                .onAppear {
                    Task { await feed.loadMore(session: session) }
                }
        } else {
            VStack(spacing: 14) {
                if feed.posts.isEmpty {
                    ContentUnavailableView {
                        Label(mode == .friends ? "今日の友だちの投稿はまだありません" : "今日の投稿はまだありません", systemImage: "camera")
                    } description: {
                        Text("今日のトピックを撮って、一番乗りしよう")
                    } actions: {
                        Button {
                            router.openCamera(origin: UnitPoint(x: 0.5, y: 0.5))
                        } label: {
                            Label("撮影する", systemImage: "camera.fill")
                        }
                        .buttonStyle(.brandFill)
                    }
                    .padding(.top, 60)
                    .padding(.bottom, 24)
                }
                if session.regularTopicsDone {
                    OverscrollIndicator(progress: overscroll / extraThreshold)
                    Text(overscroll >= extraThreshold ? "指を離して\n+αトピックを見る" : "さらにスクロールして\n+αトピックを見る")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                        .animation(.snappy, value: overscroll >= extraThreshold)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
            .padding(.bottom, 140)
        }
    }
}

/// オーバースクロールの進み具合を示すリング
struct OverscrollIndicator: View {
    let progress: CGFloat

    var body: some View {
        let p = min(max(progress, 0), 1)
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: p)
                .stroke(Color.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: p >= 1 ? "sparkles" : "chevron.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(p >= 1 ? Color.primary : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 40, height: 40)
        .scaleEffect(1 + p * 0.15)
        .animation(.snappy(duration: 0.15), value: p >= 1)
    }
}

/// 左上の「すべて / 友だち」セグメントコントロール (右のピルと同じ高さ)
struct FeedModePicker: UIViewRepresentable {
    @Binding var mode: FeedMode

    static let height: CGFloat = 44

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISegmentedControl {
        let images: [UIImage] = FeedMode.allCases.map { m in
            let img = SegmentLabel.image(symbol: m.symbol, title: m.title)
            img.accessibilityLabel = m.title
            return img
        }
        let control = UISegmentedControl(items: images)
        control.selectedSegmentIndex = FeedMode.allCases.firstIndex(of: mode) ?? 0
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        control.setContentHuggingPriority(.required, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.parent = self
        let index = FeedMode.allCases.firstIndex(of: mode) ?? 0
        if control.selectedSegmentIndex != index {
            control.selectedSegmentIndex = index
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(width: uiView.intrinsicContentSize.width + 24, height: Self.height)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: FeedModePicker
        init(_ parent: FeedModePicker) { self.parent = parent }

        @objc func changed(_ control: UISegmentedControl) {
            let cases = FeedMode.allCases
            guard cases.indices.contains(control.selectedSegmentIndex) else { return }
            Haptics.tap()
            withAnimation(.smooth) {
                parent.mode = cases[control.selectedSegmentIndex]
            }
        }
    }
}

/// UISegmentedControl はアイコンと文字を同時に表示できないため、1枚の画像にまとめる
enum SegmentLabel {
    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor
    static func image(symbol: String, title: String) -> UIImage {
        let key = symbol + title
        if let hit = cache[key] { return hit }
        let font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        let config = UIImage.SymbolConfiguration(font: font)
        let sym = UIImage(systemName: symbol, withConfiguration: config)?.withTintColor(.black, renderingMode: .alwaysOriginal) ?? UIImage()
        let text = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: UIColor.black])
        let ts = text.size()
        let gap: CGFloat = 5
        let h = ceil(max(sym.size.height, ts.height))
        let size = CGSize(width: ceil(sym.size.width + gap + ts.width), height: h)
        let img = UIGraphicsImageRenderer(size: size).image { _ in
            sym.draw(at: CGPoint(x: 0, y: (h - sym.size.height) / 2))
            text.draw(at: CGPoint(x: sym.size.width + gap, y: (h - ts.height) / 2))
        }.withRenderingMode(.alwaysTemplate)
        cache[key] = img
        return img
    }
}
