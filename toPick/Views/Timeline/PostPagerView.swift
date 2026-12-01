import SwiftUI

/// 一覧 (マイページ・トピック・カレンダーの日付) から投稿を開き、上下スクロールで前後の投稿へ移る
struct PostListRoute: Hashable {
    let posts: [Post]
    let startId: String
    var title: String = "投稿"

    // 画像データまでハッシュしないよう、ID だけで比べる
    static func == (a: PostListRoute, b: PostListRoute) -> Bool {
        a.startId == b.startId && a.title == b.title && a.posts.map(\.stableId) == b.posts.map(\.stableId)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(startId)
        hasher.combine(title)
        hasher.combine(posts.count)
    }
}

extension Post {
    var stableId: String { id ?? "" }
}

struct PostPagerView: View {
    let route: PostListRoute
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var posts: [Post] = []
    @State private var current: String?
    @State private var prepared = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 18) {
                    ForEach($posts, id: \.stableId) { $post in
                        PostCard(post: $post) { remove(post.stableId) }
                            .id(post.stableId)
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 8)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current, anchor: .top)
            .scrollIndicators(.hidden)
            .onAppear {
                guard !prepared else { return }
                prepared = true
                posts = route.posts.filter { !session.isHidden($0.authorId) }
                current = route.startId
                Task {
                    // 一覧でタップした投稿から表示する
                    try? await Task.sleep(for: .milliseconds(10))
                    proxy.scrollTo(route.startId, anchor: .top)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: String {
        if let t = posts.first(where: { $0.stableId == current })?.topicTitle { return "#\(t)" }
        return route.title
    }

    private func remove(_ id: String) {
        withAnimation(.smooth) { posts.removeAll { $0.stableId == id } }
        if posts.isEmpty { dismiss() }
    }
}
