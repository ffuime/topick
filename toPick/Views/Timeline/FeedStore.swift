import Foundation
import Observation
import FirebaseFirestore

enum FeedMode: String, CaseIterable, Identifiable, Codable {
    case all, friends

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "すべて"
        case .friends: "友だち"
        }
    }

    var symbol: String {
        switch self {
        case .all: "globe.asia.australia.fill"
        case .friends: "person.2.fill"
        }
    }
}

@MainActor
@Observable
final class FeedStore {
    var posts: [Post] = []
    var isLoading = false
    var reachedEnd = false
    var errorMessage: String?
    var mode: FeedMode = .all

    @ObservationIgnored private var lastDocument: DocumentSnapshot?
    @ObservationIgnored private var generation = 0
    private let pageSize = 8

    init(mode: FeedMode = .all) {
        self.mode = mode
    }

    func reload(session: SessionStore) async {
        generation += 1
        lastDocument = nil
        reachedEnd = false
        isLoading = false
        errorMessage = nil
        await loadMore(session: session, replacing: true)
    }

    func loadMore(session: SessionStore, replacing: Bool = false) async {
        guard !isLoading, !reachedEnd else { return }
        guard let uid = session.uid else { return }
        let gen = generation
        isLoading = true
        defer { if gen == generation { isLoading = false } }

        // タイムラインには今日 (5:00〜翌4:59) の投稿だけを並べる
        var query: Query = FS.posts.whereField("date", isEqualTo: DayClock.topicDate())
        switch mode {
        case .all:
            query = query.whereField("visibility", isEqualTo: PostVisibility.public.rawValue)
        case .friends:
            // 自分と、投稿時点で友だちだった人の投稿 (公開範囲が友だちのみでも見える)
            query = query.whereField("allowedIds", arrayContains: uid)
        }
        query = query.order(by: "createdAt", descending: true).limit(to: pageSize)
        if let lastDocument { query = query.start(afterDocument: lastDocument) }

        do {
            let snap = try await query.getDocuments()
            guard gen == generation else { return }
            let page = snap.documents.compactMap { try? $0.data(as: Post.self) }
            if replacing {
                posts = page
            } else {
                let known = Set(posts.compactMap(\.id))
                posts += page.filter { !known.contains($0.id ?? "") }
            }
            lastDocument = snap.documents.last ?? lastDocument
            if snap.documents.count < pageSize { reachedEnd = true }
            Task { await UserCache.shared.load(page.flatMap { [$0.authorId] + $0.withIds }) }
        } catch {
            guard gen == generation else { return }
            if replacing { posts = [] }
            errorMessage = error.localizedDescription
            reachedEnd = true
        }
    }

    func remove(_ id: String?) {
        posts.removeAll { $0.id == id }
    }
}
