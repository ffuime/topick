import Foundation
import FirebaseFirestore

struct AppUser: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var handle: String
    var displayName: String
    var bio: String
    var avatar: Data?
    var friends: [String]
    var createdAt: Date
    var postCount: Int
    var streak: Int
    var lastPostDate: String?
    var doneTopicIds: [String]
    /// +αトピックを最後に見た日 (この日は +α がトピック一覧に追加される)
    var extraSeenDate: String?
    /// 非公開アカウント (投稿は友だちだけに見える)
    var isPrivate: Bool?
    /// アプリ内コイン
    var coins: Int?
    /// チャレンジID -> 撮影枚数
    var challengeCounts: [String: Int]?
    /// ブロック・ミュートしているユーザー
    var blocked: [String]?
    var muted: [String]?
    /// コインで買ったもの (tag.xxx / frame.xxx / filter.xxx)
    var owned: [String]?
    /// 使用中のタグデザイン・プロフィール枠
    var tagStyle: String?
    var frame: String?
    /// ストリーク保護の所持数
    var streakFreezes: Int?
    /// マイページの背景テーマと、写真を背景にした時の版 (変わったら読み直す)
    var backdrop: String?
    var backdropVersion: Int?

    var uid: String { id ?? "" }
    var privateAccount: Bool { isPrivate ?? false }
}

enum Difficulty: Int, CaseIterable {
    case easy = 1, normal = 2, hard = 3, extreme = 4, challenge = 5

    var label: String {
        switch self {
        case .easy: "かんたん"
        case .normal: "ふつう"
        case .hard: "むずかしい"
        case .extreme: "+α"
        case .challenge: "チャレンジ"
        }
    }

    var stars: Int { min(rawValue, 4) }

    /// お題をはじめてクリアした時にもらえるコイン (チャレンジは1枚ごと)
    var coinReward: Int {
        switch self {
        case .easy: 1
        case .normal: 2
        case .hard: 3
        case .extreme: 5
        case .challenge: 3
        }
    }
}

/// 週間・月間チャレンジ
struct Challenge: Codable, Identifiable, Hashable {
    var id: String
    var kind: String
    var title: String
    var hint: String?
    var startDate: String
    var endDate: String

    var isWeekly: Bool { kind == "week" }
    var kindLabel: String { isWeekly ? "週間チャレンジ" : "月間チャレンジ" }
    var asTopic: Topic { Topic(id: id, title: title, difficulty: Difficulty.challenge.rawValue, hint: hint) }
}

enum PostVisibility: String, Codable, CaseIterable, Identifiable {
    case `public`, friends, `private`

    var id: String { rawValue }
    var label: String {
        switch self {
        case .public: "公開"
        case .friends: "友だちのみ"
        case .private: "自分のみ"
        }
    }
    var symbol: String {
        switch self {
        case .public: "globe.asia.australia.fill"
        case .friends: "person.2.fill"
        case .private: "lock.fill"
        }
    }

    /// 閲覧できる人 (自分のみは自分だけ)
    func allowedIds(uid: String, friends: [String]) -> [String] {
        self == .private ? [uid] : Array(Set([uid] + friends))
    }
}

struct Topic: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var difficulty: Int
    var hint: String?

    var level: Difficulty { Difficulty(rawValue: difficulty) ?? .normal }
}

struct DailyTopics: Codable, Hashable {
    var date: String
    var topics: [Topic]
    var extra: [Topic]

    var all: [Topic] { topics + extra }
}

struct Post: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var authorId: String
    /// 古い形式の投稿だけが持つ原寸画像 (移行後は postImages/{id} に移る)
    var image: Data?
    /// 一覧表示用の縮小画像
    var thumb: Data?
    var topicId: String?
    var topicTitle: String?
    var topicDifficulty: Int?
    var showTag: Bool
    var caption: String
    var withIds: [String]
    var date: String
    var createdAt: Date
    var reactions: [String: String]
    var commentCount: Int
    /// 公開範囲 (古い投稿は未設定 = 公開)
    var visibility: String?
    /// 閲覧できるユーザー (投稿者 + 投稿時点の友だち)
    var allowedIds: [String]?
    /// 投稿時のタグデザイン
    var tagStyle: String? = nil

    var postVisibility: PostVisibility { PostVisibility(rawValue: visibility ?? "public") ?? .public }

    /// 一覧に出す画像データ
    var displayData: Data? { thumb ?? image }
}

struct PostComment: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var authorId: String
    var text: String
    var createdAt: Date
}

struct Conversation: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var members: [String]
    var lastMessage: String?
    var lastSenderId: String?
    var lastAt: Date?
    var unread: [String: Int]?
    var pinnedBy: [String]?
    var hiddenFor: [String]?
    /// メンバーごとの最終既読時刻
    var readAt: [String: Date]?

    func other(than me: String) -> String {
        members.first(where: { $0 != me }) ?? me
    }

    func unreadCount(for me: String) -> Int { unread?[me] ?? 0 }
    func isPinned(by me: String) -> Bool { pinnedBy?.contains(me) ?? false }
    func isHidden(for me: String) -> Bool { hiddenFor?.contains(me) ?? false }
}

struct ChatMessage: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var senderId: String
    var text: String
    var createdAt: Date
    var replyToId: String?
    var replyPreview: String?
    var postId: String?
    var postTopic: String?
    var postThumb: Data?
    /// uid -> 絵文字
    var reactions: [String: String]?
}

/// コインの獲得履歴
struct CoinRecord: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var amount: Int
    var reason: String
    var postId: String?
    var createdAt: Date
}

struct AppNotification: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var type: String
    var fromId: String
    var postId: String?
    var text: String
    var createdAt: Date
    var read: Bool
}

struct FriendRequest: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var from: String
    var to: String
    var createdAt: Date
}

struct UserRoute: Hashable {
    let id: String
}

struct PostRoute: Hashable {
    let id: String
}

enum AppError: LocalizedError {
    case notSignedIn
    case handleTaken
    case invalidHandle
    case invalidLink
    case emailInUse
    case missingEmail
    case userNotFound
    case imageTooLarge
    case weakPassword
    case badCredentials
    case tooManyRequests
    case requiresRecentLogin
    case needsPassword
    case passwordMismatch
    case notEnoughCoins

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "サインインしていません。"
        case .handleTaken: "このハンドルは既に使われています。別のハンドルを選んでください。"
        case .invalidHandle: "ハンドルは半角英小文字・数字・_ の3〜20文字で入力してください。"
        case .invalidLink: "ログイン用のリンクではありません。メールのリンクをそのままコピーしてください。"
        case .emailInUse: "このメールアドレスは別のアカウントで使われています。「既存のアカウントを引き継ぐ」からログインしてください。"
        case .missingEmail: "メールアドレスを入力してください。"
        case .userNotFound: "ユーザーが見つかりません。"
        case .imageTooLarge: "画像を圧縮できませんでした。"
        case .weakPassword: "パスワードは8文字以上にしてください。"
        case .badCredentials: "ハンドル（またはメールアドレス）かパスワードが違います。"
        case .tooManyRequests: "試行回数が多すぎます。しばらく待ってからお試しください。"
        case .requiresRecentLogin: "安全のため、いったんログインし直してから操作してください。"
        case .needsPassword: "先にパスワードを設定してください。"
        case .passwordMismatch: "確認用のパスワードが一致しません。"
        case .notEnoughCoins: "コインが足りません。"
        }
    }
}
