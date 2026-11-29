import SwiftUI

struct TimelineView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @State private var feed = FeedStore()
    @State private var showTopics = false
    @State private var showNotifications = false
    @State private var showExtra = false
    @State private var extraArmed = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    CameraHero {
                        router.openCamera()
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
            }
            .scrollIndicators(.hidden)
            .refreshable { await feed.reload(session: session) }
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                let maxOffset = geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height
                return geo.contentOffset.y - max(maxOffset, 0)
            } action: { _, overscroll in
                if overscroll > 80, extraArmed, feed.reachedEnd {
                    extraArmed = false
                    Haptics.success()
                    showExtra = true
                } else if overscroll < 4 {
                    extraArmed = true
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    FeedModePicker(mode: $feed.mode)
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showNotifications = true
                    } label: {
                        Image(systemName: "bell.fill")
                            .overlay(alignment: .topTrailing) {
                                if session.unreadNotifications > 0 {
                                    Circle().fill(.red)
                                        .frame(width: 8, height: 8)
                                        .offset(x: 3, y: -2)
                                }
                            }
                    }
                    .accessibilityLabel("通知")

                    Button {
                        showTopics = true
                    } label: {
                        Image(systemName: "doc.questionmark.fill")
                    }
                    .accessibilityLabel("今日のトピック")
                }
            }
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
                TopicsSheet(mode: .extra)
            }
            .sheet(isPresented: $showNotifications) {
                NotificationsView()
            }
        }
        .task {
            if feed.posts.isEmpty { await feed.reload(session: session) }
        }
        .onChange(of: feed.mode) {
            Task { await feed.reload(session: session) }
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
                    Text(feed.mode == .friends ? "友だちの投稿はまだありません" : "まだ投稿がありません")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 24)
                }
                Image(systemName: "chevron.compact.up")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text("さらにスクロールして\n+αトピックを見る")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 72)
            .padding(.bottom, 140)
        }
    }
}

/// 左上の「すべて / 友だち」切り替え
struct FeedModePicker: View {
    @Binding var mode: FeedMode
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(FeedMode.allCases) { m in
                Button {
                    Haptics.tap()
                    withAnimation(.snappy) { mode = m }
                } label: {
                    Label(m.title, systemImage: m.symbol)
                        .font(.subheadline.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(mode == m ? Color(.systemBackground) : .primary)
                        .background {
                            if mode == m {
                                Capsule()
                                    .fill(Color.primary)
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// タイムライン最上部のカメラ (3Dモデルは後で差し替え予定のため 2D で描画)
struct CameraHero: View {
    @Environment(SessionStore.self) private var session
    let action: () -> Void

    var body: some View {
        Button(action: action) {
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
            .containerRelativeFrame(.vertical) { length, _ in length * 0.5 }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
