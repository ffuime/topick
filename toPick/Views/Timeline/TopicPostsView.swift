import SwiftUI

struct TopicRoute: Hashable {
    let id: String
    let title: String
    var difficulty: Int?
}

/// 同じトピックで撮られた写真の一覧
struct TopicPostsView: View {
    let route: TopicRoute
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(UserCache.self) private var users
    @State private var posts: [Post] = []
    @State private var loading = true
    @State private var error: String?

    private var visible: [Post] { posts.filter { !session.isHidden($0.authorId) } }

    private var pickable: Topic? { session.pickableTopics.first { $0.id == route.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    TopicTag(title: route.title, fontSize: 26)
                    HStack(spacing: 10) {
                        if let d = route.difficulty {
                            DifficultyBadge(difficulty: d)
                        }
                        Text("\(visible.count) 枚の写真")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let topic = pickable, !(session.me?.doneTopicIds.contains(topic.id) ?? false) {
                        Button {
                            router.openCamera(topic: topic)
                        } label: {
                            Label("このトピックを撮る", systemImage: "camera.fill")
                        }
                        .buttonStyle(.brandFill)
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else if let error {
                    ContentUnavailableView("読み込めませんでした", systemImage: "wifi.exclamationmark", description: Text(error))
                } else if visible.isEmpty {
                    ContentUnavailableView("まだ写真がありません", systemImage: "photo.on.rectangle", description: Text("一番乗りで撮ってみよう"))
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
                        ForEach(visible) { post in
                            NavigationLink(value: PostListRoute(posts: visible, startId: post.stableId, title: "#\(route.title)")) {
                                PhotoFrame(image: ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.displayData))
                                    .overlay(alignment: .bottomLeading) {
                                        HStack(spacing: 6) {
                                            UserAvatar(id: post.authorId, size: 24)
                                            UserName(id: post.authorId)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                                .shadow(color: .black.opacity(0.5), radius: 4)
                                        }
                                        .padding(8)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }
            .padding(.bottom, 40)
        }
        .navigationTitle("#\(route.title)")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { if posts.isEmpty { await load() } }
    }

    private func load() async {
        guard let uid = session.uid else { return }
        do {
            posts = try await PostService.topicPosts(topicId: route.id, viewer: uid)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}
