import Foundation
import UIKit
import FirebaseFirestore

// MARK: - Posts

enum PostService {
    static let reactionEmojis = ["❤️", "😂", "😮", "🔥", "👏", "🥹", "😍", "🤣", "😭", "🙌", "👍", "💯", "✨", "🎉", "😳", "🤔", "🥺", "😎", "🙏", "💖", "🤩", "😆", "🫶", "👀"]

    static func create(
        image: UIImage,
        topic: Topic?,
        showTag: Bool,
        caption: String,
        withIds: [String],
        me: AppUser
    ) async throws {
        let uid = me.uid
        let jpeg = try ImageCodec.postJPEG(image)
        let today = DayClock.topicDate()
        let post = Post(
            id: nil,
            authorId: uid,
            image: jpeg,
            topicId: topic?.id,
            topicTitle: topic?.title,
            topicDifficulty: topic?.difficulty,
            showTag: topic != nil && showTag,
            caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
            withIds: withIds,
            date: today,
            createdAt: .now,
            reactions: [:],
            commentCount: 0
        )
        let ref = FS.posts.document()
        let batch = FS.db.batch()
        try batch.setData(from: post, forDocument: ref)

        // 連続投稿日数・達成トピック
        var streak = me.streak
        if me.lastPostDate == today {
            // 同日: 変化なし
        } else if me.lastPostDate == DayClock.date(byAdding: -1) {
            streak += 1
        } else {
            streak = 1
        }
        var done = me.doneTopicIds.filter { $0.hasPrefix(today) }
        if let tid = topic?.id, !done.contains(tid) { done.append(tid) }
        batch.updateData([
            "postCount": FieldValue.increment(Int64(1)),
            "streak": max(streak, 1),
            "lastPostDate": today,
            "doneTopicIds": done,
        ], forDocument: FS.users.document(uid))
        try await batch.commit()

        for friend in withIds {
            await NotificationService.notify(
                to: friend, from: uid, type: "with", postId: ref.documentID,
                text: "あなたを「一緒にいた人」に追加しました"
            )
        }
    }

    static func react(postId: String, authorId: String, uid: String, emoji: String?) async {
        let value: Any
        if let emoji { value = emoji } else { value = FieldValue.delete() }
        try? await FS.posts.document(postId).updateData(["reactions.\(uid)": value])
        if let emoji {
            await NotificationService.notify(to: authorId, from: uid, type: "reaction", postId: postId, text: "\(emoji) でリアクションしました")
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

    static func delete(postId: String) async throws {
        try await FS.posts.document(postId).delete()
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

    static func userPosts(_ uid: String, after: DocumentSnapshot?, limit: Int = 12) async throws -> ([Post], DocumentSnapshot?) {
        var q: Query = FS.posts.whereField("authorId", isEqualTo: uid)
            .order(by: "createdAt", descending: true)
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

    static func remove(friend: String, me: String) async throws {
        let batch = FS.db.batch()
        batch.updateData(["friends": FieldValue.arrayRemove([friend])], forDocument: FS.users.document(me))
        batch.updateData(["friends": FieldValue.arrayRemove([me])], forDocument: FS.users.document(friend))
        try await batch.commit()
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
        post: Post? = nil
    ) async throws {
        let cid = conversationId(me, other)
        let convRef = FS.conversations.document(cid)
        let msgRef = convRef.collection("messages").document()

        var thumb: Data?
        if let post, let img = UIImage(data: post.image) {
            thumb = try? ImageCodec.thumbnail(img)
        }
        let message = ChatMessage(
            id: nil,
            senderId: me,
            text: text,
            createdAt: .now,
            replyToId: replyTo?.id,
            replyPreview: replyTo.map { preview(of: $0) },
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
