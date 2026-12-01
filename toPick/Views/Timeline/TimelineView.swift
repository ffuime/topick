import SwiftUI

struct TimelineView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    /// 最後に開いていた「すべて / 友だち」を保存
    @AppStorage("feedMode") private var mode: FeedMode = .all
    @State private var showTopics = false
    @State private var showNotifications = false
    @State private var showExtra = false
    /// 表示中のフィードのスクロール量 (カメラ部分を追従させる)
    @State private var heroOffset: CGFloat = 0

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let heroHeight = (geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom) * 0.5
                ZStack(alignment: .top) {
                    // 「タップして撮影」はページ送りしても動かない (縦スクロールには追従)
                    CameraHero()
                        .frame(height: heroHeight)
                        .offset(y: -heroOffset)
                        .allowsHitTesting(false)

                    // 「すべて / 友だち」は横スワイプでも切り替えられる
                    TabView(selection: $mode) {
                        ForEach(FeedMode.allCases) { m in
                            FeedPage(
                                mode: m,
                                isActive: mode == m,
                                heroHeight: heroHeight,
                                insets: geo.safeAreaInsets,
                                onHeroTap: { router.openCamera(origin: UnitPoint(x: 0.5, y: 0.3)) },
                                onScroll: { if mode == m { heroOffset = $0 } },
                                onOpenExtra: { showExtra = true }
                            )
                            .tag(m)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .ignoresSafeArea()
                }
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
    let mode: FeedMode
    let isActive: Bool
    let heroHeight: CGFloat
    /// ナビゲーションバー・タブバーの分。スクロール内容はバーの下まで広げつつ、この分だけ余白を取る
    let insets: EdgeInsets
    let onHeroTap: () -> Void
    let onScroll: (CGFloat) -> Void
    let onOpenExtra: () -> Void

    @State private var feed: FeedStore
    @State private var overscroll: CGFloat = 0
    @State private var lastOffset: CGFloat = 0

    /// 指を離した時にこれ以上引っぱっていれば +αトピックを開く
    private let extraThreshold: CGFloat = 40

    init(
        mode: FeedMode,
        isActive: Bool,
        heroHeight: CGFloat,
        insets: EdgeInsets,
        onHeroTap: @escaping () -> Void,
        onScroll: @escaping (CGFloat) -> Void,
        onOpenExtra: @escaping () -> Void
    ) {
        self.mode = mode
        self.isActive = isActive
        self.heroHeight = heroHeight
        self.insets = insets
        self.onHeroTap = onHeroTap
        self.onScroll = onScroll
        self.onOpenExtra = onOpenExtra
        _feed = State(initialValue: FeedStore(mode: mode))
    }

    private var canOpenExtra: Bool { feed.reachedEnd && session.regularTopicsDone }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // 背面のカメラ部分をタップできるよう、同じ高さの透明な領域を置く
                Color.clear
                    .frame(height: heroHeight)
                    .contentShape(Rectangle())
                    .onTapGesture { onHeroTap() }
                    .accessibilityLabel("タップして撮影")
                    .accessibilityAddTraits(.isButton)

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
        }
        .scrollIndicators(.hidden)
        .contentMargins(.top, insets.top, for: .scrollContent)
        .contentMargins(.bottom, insets.bottom, for: .scrollContent)
        .ignoresSafeArea()
        .refreshable { await feed.reload(session: session) }
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top
        } action: { _, value in
            lastOffset = value
            if isActive { onScroll(value) }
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
        .onChange(of: isActive) { _, active in
            if active { onScroll(lastOffset) }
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
                    Text(mode == .friends ? "友だちの投稿はまだありません" : "まだ投稿がありません")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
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
            .padding(.top, 72)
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

/// タイムライン最上部のカメラ (3Dモデルは後で差し替え予定のため 2D で描画)
struct CameraHero: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            LogoView()
                .frame(width: 120)
            CameraIllustration()
                .frame(width: 190, height: 140)
                .phaseAnimator([0.0, 1.0]) { content, phase in
                    content
                        .rotationEffect(.degrees(phase == 0 ? -4 : 3))
                        .offset(y: phase == 0 ? -4 : 4)
                } animation: { _ in .easeInOut(duration: 2.4) }
            VStack(spacing: 4) {
                Text("タップして撮影")
                    .font(.headline)
                if let first = session.today?.topics.first {
                    Text("今日のトピック: #\(first.title) ほか")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

struct CameraIllustration: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                // ファインダー部
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary)
                    .frame(width: w * 0.34, height: h * 0.2)
                    .position(x: w * 0.5, y: h * 0.14)
                // シャッター
                Capsule()
                    .fill(Color.primary)
                    .frame(width: w * 0.14, height: h * 0.09)
                    .position(x: w * 0.2, y: h * 0.17)
                // ボディ
                RoundedRectangle(cornerRadius: h * 0.16, style: .continuous)
                    .fill(Color.primary)
                    .frame(width: w, height: h * 0.78)
                    .position(x: w * 0.5, y: h * 0.6)
                // レンズ
                Circle()
                    .fill(Color(.systemBackground))
                    .frame(width: h * 0.62)
                    .position(x: w * 0.5, y: h * 0.6)
                Circle()
                    .fill(Color.primary)
                    .frame(width: h * 0.48)
                    .position(x: w * 0.5, y: h * 0.6)
                Circle()
                    .fill(
                        RadialGradient(colors: [Color(.systemGray2), Color(.systemGray6)], center: .topLeading, startRadius: 2, endRadius: h * 0.3)
                    )
                    .frame(width: h * 0.34)
                    .position(x: w * 0.5, y: h * 0.6)
                Circle()
                    .fill(.white.opacity(0.8))
                    .frame(width: h * 0.07)
                    .position(x: w * 0.45, y: h * 0.54)
                // フラッシュ
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(.systemBackground))
                    .frame(width: w * 0.12, height: h * 0.07)
                    .position(x: w * 0.83, y: h * 0.36)
            }
        }
    }
}
