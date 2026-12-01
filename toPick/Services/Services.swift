import Foundation
import UIKit
import FirebaseFirestore

// MARK: - Posts

enum PostService {
    static let reactionEmojis = ["❤️", "😂", "😮", "🔥", "👏", "🥹", "😍", "🤣", "😭", "🙌", "👍", "💯", "✨", "🎉", "😳", "🤔", "🥺", "😎", "🙏", "💖", "🤩", "😆", "🫶", "👀"]

    /// 投稿して、もらえたコインの枚数を返す
    @discardableResult
    static func create(
        image: UIImage,
        topic: Topic?,
        showTag: Bool,
        caption: String,
        withIds: [String],
        visibility: PostVisibility,
        me: AppUser
    ) async throws -> Int {
        let uid = me.uid
        let jpeg = try ImageCodec.postJPEG(image)
        let preview = try ImageCodec.preview(image)
        let today = DayClock.topicDate()
        let post = Post(
            id: nil,
            authorId: uid,
            image: nil,
            thumb: preview,
            topicId: topic?.id,
            topicTitle: topic?.title,
            topicDifficulty: topic?.difficulty,
            showTag: topic != nil && showTag,
            caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
            withIds: withIds,
            date: today,
            createdAt: .now,
            reactions: [:],
            commentCount: 0,
            visibility: visibility.rawValue,
            allowedIds: visibility.allowedIds(uid: uid, friends: me.friends),
            tagStyle: topic != nil && showTag ? me.tagStyle : nil
        )
        let ref = FS.posts.document()
        let batch = FS.db.batch()
        try batch.setData(from: post, forDocument: ref)
        // 原寸は別ドキュメントに置き、拡大・保存の時だけ読み込む
        batch.setData([
            "authorId": uid,
            "image": jpeg,
            "date": today,
            "createdAt": Timestamp(date: .now),
        ], forDocument: FS.db.collection("postImages").document(ref.documentID))

        // 連続投稿日数・達成トピック
        var streak = me.streak
        var usedFreezes = 0
        if me.lastPostDate == today {
            // 同日: 変化なし
        } else if me.lastPostDate == DayClock.date(byAdding: -1) {
            streak += 1
        } else {
            // ストリーク保護で、撮り忘れた日を埋める
            if me.lastPostDate == DayClock.date(byAdding: -2), me.freezes >= 1 {
                streak += 1
                usedFreezes = 1
            } else if me.lastPostDate == DayClock.date(byAdding: -3), me.freezes >= 2 {
                streak += 1
                usedFreezes = 2
            } else {
                streak = 1
            }
        }
        var done = me.doneTopicIds.filter { $0.hasPrefix(today) }
        var coins = 0
        var userUpdate: [String: Any] = [
            "postCount": FieldValue.increment(Int64(1)),
            "streak": max(streak, 1),
            "streakFreezes": FieldValue.increment(Int64(-usedFreezes)),
            "lastPostDate": today,
        ]
        if let topic {
            if topic.level == .challenge {
                // チャレンジは撮った枚数を数え、1枚ごとにコイン
                coins = Difficulty.challenge.coinReward
                userUpdate["challengeCounts.\(topic.id)"] = FieldValue.increment(Int64(1))
            } else if !done.contains(topic.id) {
                // 日替わりのお題は、はじめてクリアした時だけコイン
                coins = topic.level.coinReward
                done.append(topic.id)
            }
        }
        userUpdate["doneTopicIds"] = done
        if coins > 0, let topic {
            userUpdate["coins"] = FieldValue.increment(Int64(coins))
            let kind = topic.level == .challenge ? "チャレンジ" : topic.level.label
            batch.setData([
                "amount": coins,
                "reason": "\(kind)「\(topic.title)」",
                "postId": ref.documentID,
                "createdAt": Timestamp(date: .now),
            ], forDocument: FS.users.document(uid).collection("coinHistory").document())
        }
        batch.updateData(userUpdate, forDocument: FS.users.document(uid))
        try await batch.commit()

        // 自分のみの投稿は、一緒にいた人にも知らせない
        for friend in (visibility == .private ? [] : withIds) {
            await NotificationService.notify(
                to: friend, from: uid, type: "with", postId: ref.documentID,
                text: "あなたを「一緒にいた人」に追加しました"
            )
        }
        return coins
    }

    /// 原寸画像を読み込む (古い投稿は原寸が削除済みのことがある)
    static func fullImage(of post: Post) async -> UIImage? {
        guard let id = post.id else { return nil }
        let key = "full-\(id)"
        if let hit = ImageCache.shared.image(for: key, data: nil) { return hit }
        if let data = post.image { return ImageCache.shared.image(for: key, data: data) }
        guard let snap = try? await FS.db.collection("postImages").document(id).getDocument(),
              let data = snap.data()?["image"] as? Data else { return nil }
        return ImageCache.shared.image(for: key, data: data)
    }

    /// コインの獲得履歴 (新しい順)
    static func coinHistory(uid: String) async throws -> [CoinRecord] {
        let snap = try await FS.users.document(uid).collection("coinHistory")
            .order(by: "createdAt", descending: true)
            .limit(to: 100)
            .getDocuments()
        return snap.documents.compactMap { try? $0.data(as: CoinRecord.self) }
    }

    static func setVisibility(postId: String, _ visibility: PostVisibility, uid: String, friends: [String]) async throws {
        try await FS.posts.document(postId).updateData([
            "visibility": visibility.rawValue,
            "allowedIds": visibility.allowedIds(uid: uid, friends: friends),
        ])
    }

    static func react(postId: String, authorId: String, uid: String, emoji: String?) async {
        let value: Any
        if let emoji { value = emoji } else { value = FieldValue.delete() }
        try? await FS.posts.document(postId).updateData(["reactions.\(uid)": value])
        if let emoji {
            let text = SuperReaction.from(emoji).map { "スーパーリアクション「\($0.name)」を送りました" } ?? "\(emoji) でリアクションしました"
            await NotificationService.notify(to: authorId, from: uid, type: "reaction", postId: postId, text: text)
        }
    }

    static func report(postId: String, uid: String, reason: String) async {
        _ = try? await FS.db.collection("reports").addDocument(data: [
            "postId": postId,
            "reporterId": uid,
            "reason": reason,
            "createdAt": Timestamp(date: .now),
        ])
    }

    static func delete(postId: String, authorId: String) async throws {
        let batch = FS.db.batch()
        batch.deleteDocument(FS.posts.document(postId))
        batch.deleteDocument(FS.db.collection("postImages").document(postId))
        batch.updateData(["postCount": FieldValue.increment(Int64(-1))], forDocument: FS.users.document(authorId))
        try await batch.commit()
    }

    /// 実際に残っている投稿数を数え直す (削除済みを含めないため)
    static func recountMyPosts(uid: String) async {
        guard let snap = try? await FS.posts.whereField("authorId", isEqualTo: uid).count.getAggregation(source: .server) else { return }
        let count = snap.count.intValue
        try? await FS.users.document(uid).updateData(["postCount": count])
    }

    static func fetch(_ id: String) async -> Post? {
        try? await FS.posts.document(id).getDocument(as: Post.self)
    }

    static func comments(postId: String) async -> [PostComment] {
        let snap = try? await FS.posts.document(postId).collection("comments")
            .order(by: "createdAt").limit(toLast: 200).getDocuments()
        return snap?.documents.compactMap { try? $0.data(as: PostComment.self) } ?? []
    }

    static func addComment(post: Post, text: String, uid: String) async throws -> PostComment {
        guard let postId = post.id else { throw AppError.userNotFound }
        let comment = PostComment(id: nil, authorId: uid, text: text, createdAt: .now)
        let ref = FS.posts.document(postId).collection("comments").document()
        let batch = FS.db.batch()
        try batch.setData(from: comment, forDocument: ref)
        batch.updateData(["commentCount": FieldValue.increment(Int64(1))], forDocument: FS.posts.document(postId))
        try await batch.commit()
        await NotificationService.notify(to: post.authorId, from: uid, type: "comment", postId: postId, text: "コメント: \(text.prefix(40))")
        var saved = comment
        saved.id = ref.documentID
        return saved
    }

    /// 同じトピックの投稿 (公開 + 自分が見られる友だち限定)
    static func topicPosts(topicId: String, viewer: String) async throws -> [Post] {
        // 等価条件だけのクエリなので複合インデックスは不要。並べ替えは端末で行う
        async let pub = FS.posts
            .whereField("topicId", isEqualTo: topicId)
            .whereField("visibility", isEqualTo: "public")
            .limit(to: 120)
            .getDocuments()
        async let mine = FS.posts
            .whereField("topicId", isEqualTo: topicId)
            .whereField("allowedIds", arrayContains: viewer)
            .limit(to: 120)
            .getDocuments()
        var seen = Set<String>()
        var result: [Post] = []
        for doc in try await pub.documents + mine.documents {
            guard !seen.contains(doc.documentID), let p = try? doc.data(as: Post.self) else { continue }
            seen.insert(doc.documentID)
            result.append(p)
        }
        return result.sorted { $0.createdAt > $1.createdAt }
    }

    /// 自分の投稿を期間で取得 (思い出カレンダー用)
    static func posts(of uid: String, from start: Date, to end: Date) async throws -> [Post] {
        let snap = try await FS.posts
            .whereField("authorId", isEqualTo: uid)
            .whereField("createdAt", isGreaterThanOrEqualTo: Timestamp(date: start))
            .whereField("createdAt", isLessThan: Timestamp(date: end))
            .order(by: "createdAt", descending: true)
            .limit(to: 150)
            .getDocuments()
        return snap.documents.compactMap { try? $0.data(as: Post.self) }
    }

    /// プロフィールの投稿一覧。見られる範囲 (自分 / 友だち / 公開のみ) で絞る
    static func userPosts(_ uid: String, viewer: String, isFriend: Bool, after: DocumentSnapshot?, limit: Int = 12) async throws -> ([Post], DocumentSnapshot?) {
        var q: Query = FS.posts.whereField("authorId", isEqualTo: uid)
        if uid != viewer {
            q = isFriend
                ? q.whereField("allowedIds", arrayContains: viewer)
                : q.whereField("visibility", isEqualTo: PostVisibility.public.rawValue)
        }
        q = q.order(by: "createdAt", descending: true)
            .limit(to: limit)
        if let after { q = q.start(afterDocument: after) }
        let snap = try await q.getDocuments()
        return (snap.documents.compactMap { try? $0.data(as: Post.self) }, snap.documents.last)
    }
}

// MARK: - Notifications

enum NotificationService {
    static func notify(to: String, from: String, type: String, postId: String?, text: String) async {
        guard to != from, !to.isEmpty else { return }
        var data: [String: Any] = [
            "type": type,
            "fromId": from,
            "text": text,
            "createdAt": Timestamp(date: .now),
            "read": false,
        ]
        if let postId { data["postId"] = postId }
        _ = try? await FS.users.document(to).collection("notifications").addDocument(data: data)
    }

    static func markAllRead(uid: String, items: [AppNotification]) async {
        let unread = items.filter { !$0.read }.compactMap(\.id)
        guard !unread.isEmpty else { return }
        let batch = FS.db.batch()
        for id in unread.prefix(400) {
            batch.updateData(["read": true], forDocument: FS.users.document(uid).collection("notifications").document(id))
        }
        try? await batch.commit()
    }
}

// MARK: - Friends

enum FriendService {
    static func requestId(from: String, to: String) -> String { "\(from)_\(to)" }

    static func sendRequest(from: String, to: String) async throws {
        try await FS.db.collection("friendRequests").document(requestId(from: from, to: to)).setData([
            "from": from,
            "to": to,
            "createdAt": Timestamp(date: .now),
        ])
        await NotificationService.notify(to: to, from: from, type: "friendRequest", postId: nil, text: "友だち申請が届きました")
    }

    static func cancelRequest(from: String, to: String) async {
        try? await FS.db.collection("friendRequests").document(requestId(from: from, to: to)).delete()
    }

    /// 申請を承認: 自分と相手の friends に追加してから申請を削除
    static func accept(_ request: FriendRequest, me: String) async throws {
        let batch = FS.db.batch()
        batch.updateData(["friends": FieldValue.arrayUnion([request.from])], forDocument: FS.users.document(me))
        batch.updateData(["friends": FieldValue.arrayUnion([me])], forDocument: FS.users.document(request.from))
        try await batch.commit()
        try? await FS.db.collection("friendRequests").document(requestId(from: request.from, to: me)).delete()
        await NotificationService.notify(to: request.from, from: me, type: "friendAccepted", postId: nil, text: "友だち申請を承認しました")
    }

    static func decline(_ request: FriendRequest) async {
        guard let id = request.id else { return }
        try? await FS.db.collection("friendRequests").document(id).delete()
    }

    /// ブロック: 友だちを解除し、申請も取り消す
    static func block(_ other: String, me: String, isFriend: Bool) async throws {
        try await FS.users.document(me).updateData([
            "blocked": FieldValue.arrayUnion([other]),
            "muted": FieldValue.arrayRemove([other]),
        ])
        if isFriend { try? await remove(friend: other, me: me) }
        try? await FS.db.collection("friendRequests").document(requestId(from: me, to: other)).delete()
        try? await FS.db.collection("friendRequests").document(requestId(from: other, to: me)).delete()
    }

    static func unblock(_ other: String, me: String) async throws {
        try await FS.users.document(me).updateData(["blocked": FieldValue.arrayRemove([other])])
    }

    static func setMuted(_ other: String, _ muted: Bool, me: String) async throws {
        try await FS.users.document(me).updateData([
            "muted": muted ? FieldValue.arrayUnion([other]) : FieldValue.arrayRemove([other]),
        ])
    }

    static func remove(friend: String, me: String) async throws {
        let batch = FS.db.batch()
        batch.updateData(["friends": FieldValue.arrayRemove([friend])], forDocument: FS.users.document(me))
        batch.updateData(["friends": FieldValue.arrayRemove([me])], forDocument: FS.users.document(friend))
        try await batch.commit()
    }
}

// MARK: - Account deletion

enum AccountWiper {
    /// アカウントのデータをすべて削除する (Auth の削除は呼び出し側)
    static func wipe(uid: String, me: AppUser) async throws {
        let db = FS.db
        // 投稿と原寸画像
        let posts = try await FS.posts.whereField("authorId", isEqualTo: uid).getDocuments()
        for doc in posts.documents {
            try? await db.collection("postImages").document(doc.documentID).delete()
            try await doc.reference.delete()
        }
        // メッセージ (会話ごと削除)
        let convs = try await FS.conversations.whereField("members", arrayContains: uid).getDocuments()
        for conv in convs.documents {
            let msgs = try await conv.reference.collection("messages").getDocuments()
            try await deleteAll(msgs.documents)
            try await conv.reference.delete()
        }
        // 友だち
        for friend in me.friends {
            try? await FS.users.document(friend).updateData(["friends": FieldValue.arrayRemove([uid])])
        }
        // 友だち申請
        for field in ["from", "to"] {
            if let snap = try? await db.collection("friendRequests").whereField(field, isEqualTo: uid).getDocuments() {
                try? await deleteAll(snap.documents)
            }
        }
        // 通知・コイン履歴
        for sub in ["notifications", "coinHistory", "backdrop"] {
            if let snap = try? await FS.users.document(uid).collection(sub).getDocuments() {
                try? await deleteAll(snap.documents)
            }
        }
        try? await db.collection("handles").document(me.handle).delete()
        try await FS.users.document(uid).delete()
    }

    private static func deleteAll(_ docs: [QueryDocumentSnapshot]) async throws {
        var index = 0
        while index < docs.count {
            let batch = FS.db.batch()
            for doc in docs[index..<min(index + 400, docs.count)] { batch.deleteDocument(doc.reference) }
            try await batch.commit()
            index += 400
        }
    }
}

// MARK: - Chat

enum ChatService {
    static func conversationId(_ a: String, _ b: String) -> String {
        [a, b].sorted().joined(separator: "_")
    }

    static func send(
        from me: String,
        to other: String,
        text: String,
        replyTo: ChatMessage? = nil,
        quote: String? = nil,
        post: Post? = nil
    ) async throws {
        let cid = conversationId(me, other)
        let convRef = FS.conversations.document(cid)
        let msgRef = convRef.collection("messages").document()

        var thumb: Data?
        if let post, let data = post.displayData, let img = UIImage(data: data) {
            thumb = try? ImageCodec.thumbnail(img)
        }
        let message = ChatMessage(
            id: nil,
            senderId: me,
            text: text,
            createdAt: .now,
            replyToId: replyTo?.id,
            replyPreview: replyTo.map { preview(of: $0) } ?? quote,
            postId: post?.id,
            postTopic: post?.topicTitle,
            postThumb: thumb
        )
        let summary: String
        if !text.isEmpty { summary = text }
        else if let t = post?.topicTitle { summary = "#\(t) の写真を送信しました" }
        else { summary = "写真を送信しました" }

        let batch = FS.db.batch()
        batch.setData([
            "members": [me, other].sorted(),
            "lastMessage": summary,
            "lastSenderId": me,
            "lastAt": Timestamp(date: .now),
            "unread": [other: FieldValue.increment(Int64(1)), me: 0] as [String: Any],
            "hiddenFor": [String](),
        ], forDocument: convRef, merge: true)
        try batch.setData(from: message, forDocument: msgRef)
        try await batch.commit()
    }

    static func preview(of message: ChatMessage) -> String {
        if !message.text.isEmpty { return String(message.text.prefix(60)) }
        if let t = message.postTopic { return "#\(t)" }
        return "写真"
    }

    static func markRead(cid: String, me: String) async {
        try? await FS.conversations.document(cid).updateData([
            "unread.\(me)": 0,
            "readAt.\(me)": Timestamp(date: .now),
        ])
    }

    static func react(cid: String, messageId: String, uid: String, emoji: String?) async {
        let value: Any
        if let emoji { value = emoji } else { value = FieldValue.delete() }
        try? await FS.conversations.document(cid).collection("messages").document(messageId)
            .updateData(["reactions.\(uid)": value])
    }

    static func hide(cid: String, me: String) async {
        try? await FS.conversations.document(cid).updateData(["hiddenFor": FieldValue.arrayUnion([me])])
    }

    static func setPinned(cid: String, me: String, pinned: Bool) async {
        try? await FS.conversations.document(cid).updateData([
            "pinnedBy": pinned ? FieldValue.arrayUnion([me]) : FieldValue.arrayRemove([me])
        ])
    }
}
