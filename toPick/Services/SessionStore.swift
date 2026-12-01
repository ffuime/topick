import Foundation
import SwiftUI
import Observation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

enum SessionPhase: Equatable {
    case loading
    case notConfigured
    case signedOut
    case ready
    case failed(String)
}

@MainActor
@Observable
final class SessionStore {
    var phase: SessionPhase = .loading
    var uid: String?
    var me: AppUser?
    var accountEmail: String?
    var isAnonymous = true

    var topicDate: String = DayClock.topicDate()
    var today: DailyTopics?
    var topicsLoaded = false
    /// 今週・今月のチャレンジ
    var challenges: [Challenge] = []

    var conversations: [Conversation] = []
    var notifications: [AppNotification] = []
    var incomingRequests: [FriendRequest] = []
    var outgoingRequests: [FriendRequest] = []

    /// 投稿が完了するたびに増える (タイムラインの再読み込み用)
    var feedVersion = 0
    /// アカウント切り替えのアニメーション中に表示する切替先
    var switchingTo: AccountSlot?

    /// アカウントが変わるたびに変わる (画面を作り直すためのキー)
    var accountKey: String { AccountStore.shared.currentSlot + "/" + (uid ?? "-") }

    var unreadMessages: Int {
        guard let uid else { return 0 }
        return conversations.filter { !$0.isHidden(for: uid) }.reduce(0) { $0 + $1.unreadCount(for: uid) }
    }

    var unreadNotifications: Int {
        notifications.filter { !$0.read }.count + incomingRequests.count
    }

    var friends: [String] { me?.friends ?? [] }
    /// アカウント削除中 (プロフィール文書を作り直さないため)
    @ObservationIgnored private var deleting = false

    /// 自分がブロックしている、または相手にブロックされている
    func isBlocked(_ other: String) -> Bool {
        guard let me, let uid, other != uid else { return false }
        if (me.blocked ?? []).contains(other) { return true }
        return (UserCache.shared.users[other]?.blocked ?? []).contains(uid)
    }

    /// タイムラインなどに出さない (ブロック or ミュート)
    func isHidden(_ other: String) -> Bool {
        isBlocked(other) || (me?.muted ?? []).contains(other)
    }

    /// アカウントを削除する (データ → ログイン情報の順)
    func deleteAccount(password: String) async throws {
        guard let user = FirebaseContext.auth.currentUser, let me, let uid else { throw AppError.notSignedIn }
        if !user.isAnonymous, let email = user.email {
            do {
                let credential = EmailAuthProvider.credential(withEmail: email, password: password)
                try await user.reauthenticate(with: credential)
            } catch let error as NSError {
                throw Self.mapAuthError(error)
            }
        }
        deleting = true
        teardown()
        do {
            try await AccountWiper.wipe(uid: uid, me: me)
            try await user.delete()
        } catch let error as NSError {
            deleting = false
            listenMe(uid)
            throw Self.mapAuthError(error)
        }
        deleting = false
        signOut()
    }

    /// 今日の通常トピック (易・中・難) をすべて撮影したか
    var regularTopicsDone: Bool {
        guard let today, let me, !today.topics.isEmpty else { return false }
        return today.topics.allSatisfy { me.doneTopicIds.contains($0.id) }
    }

    /// +αトピックを一度見て、一覧に追加済みか
    var extraUnlocked: Bool {
        today != nil && me?.extraSeenDate == topicDate
    }

    /// いま表示してよいトピック (+α は解放後のみ)
    var visibleTopics: [Topic] {
        guard let today else { return [] }
        return today.topics + (extraUnlocked ? today.extra : [])
    }

    /// 撮影時に選べるお題 (日替わり + チャレンジ)
    var pickableTopics: [Topic] {
        visibleTopics + challenges.map(\.asTopic)
    }

    func challengeCount(_ id: String) -> Int {
        me?.challengeCounts?[id] ?? 0
    }

    func markExtraSeen() async {
        guard let uid, regularTopicsDone, me?.extraSeenDate != topicDate else { return }
        try? await FS.users.document(uid).updateData(["extraSeenDate": topicDate])
    }

    @ObservationIgnored private var started = false
    @ObservationIgnored private var authHandle: AuthStateDidChangeListenerHandle?
    @ObservationIgnored private var listeners: [ListenerRegistration] = []
    @ObservationIgnored private var topicsListener: ListenerRegistration?

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        guard FirebaseBootstrap.isConfigured else {
            phase = .notConfigured
            return
        }
        attachAuth()
    }

    /// いまのアカウント枠の Auth を監視する
    private func attachAuth() {
        let slot = AccountStore.shared.currentSlot
        FirebaseContext.app = FirebaseContext.app(for: slot)
        authHandle = FirebaseContext.auth.addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                // 切り替え前のアカウントからの遅れた通知は無視する
                guard AccountStore.shared.currentSlot == slot else { return }
                self?.handleAuth(user)
            }
        }
    }

    private func handleAuth(_ user: User?) {
        guard let user else {
            teardown()
            uid = nil
            me = nil
            needsDetails = false
            accountEmail = nil
            phase = .signedOut
            return
        }
        isAnonymous = user.isAnonymous
        accountEmail = user.email
        if uid == user.uid { return }
        teardown()
        uid = user.uid
        me = nil
        needsDetails = UserDefaults.standard.bool(forKey: detailsKey(user.uid))
        phase = .loading
        listenMe(user.uid)
        listenConversations(user.uid)
        listenNotifications(user.uid)
        listenRequests(user.uid)
        listenTopics()
    }

    // MARK: - Accounts

    /// 別のアカウント枠に切り替える (ログイン状態は枠ごとに保持される)
    func switchAccount(to slot: String) {
        guard FirebaseBootstrap.isConfigured, slot != AccountStore.shared.currentSlot else { return }
        if let authHandle { FirebaseContext.auth.removeStateDidChangeListener(authHandle) }
        authHandle = nil
        teardown()
        uid = nil
        me = nil
        today = nil
        topicsLoaded = false
        phase = .loading
        needsDetails = false
        switchingTo = AccountStore.shared.slots.first { $0.id == slot }
        AccountStore.shared.setCurrent(slot)
        attachAuth()
        feedVersion += 1
        // 切り替えアニメーションは最低限見せてから、読み込みが終わり次第消す
        Task {
            try? await Task.sleep(for: .milliseconds(850))
            for _ in 0..<40 where phase == .loading {
                try? await Task.sleep(for: .milliseconds(100))
            }
            withAnimation(.smooth(duration: 0.45)) { switchingTo = nil }
        }
    }

    /// 直前に使っていたアカウントへ
    func switchToPrevious() {
        let store = AccountStore.shared
        guard let prev = store.previousSlot,
              store.slots.contains(where: { $0.id == prev && $0.handle != nil }) else { return }
        Haptics.success()
        switchAccount(to: prev)
    }

    /// 新しいアカウントを追加 (ログイン / 新規登録画面へ)
    func addAccount() {
        let slot = AccountStore.shared.createSlot()
        switchAccount(to: slot)
    }

    /// 追加途中 (プロフィール未作成) で戻れるか
    var canCancelAddingAccount: Bool {
        let store = AccountStore.shared
        return store.slots.contains { $0.id != store.currentSlot && $0.handle != nil }
    }

    func cancelAddingAccount() {
        let store = AccountStore.shared
        let slot = store.currentSlot
        let fallback = store.slots.first { $0.id != slot && $0.handle != nil }?.id
        guard let back = (store.previousSlot.flatMap { p in store.slots.contains { $0.id == p && $0.handle != nil } ? p : nil }) ?? fallback else { return }
        switchAccount(to: back)
        if let app = FirebaseContext.app(for: slot) { try? Auth.auth(app: app).signOut() }
        store.remove(slot)
    }

    /// 端末からアカウントを外す (ログアウト)
    func removeAccount(_ slot: String) {
        let store = AccountStore.shared
        if slot == store.currentSlot {
            signOut()
            return
        }
        if let app = FirebaseContext.app(for: slot) { try? Auth.auth(app: app).signOut() }
        store.remove(slot)
    }
    private func teardown() {
        listeners.forEach { $0.remove() }
        listeners.removeAll()
        topicsListener?.remove()
        topicsListener = nil
        challengeListeners.forEach { $0.remove() }
        challengeListeners = []
        challenges = []
        conversations = []
        notifications = []
        incomingRequests = []
        outgoingRequests = []
    }

    /// アプリがアクティブになった時などに日付の切り替わりを確認
    func refreshDay() {
        let d = DayClock.topicDate()
        if d != topicDate {
            topicDate = d
            listenTopics()
            feedVersion += 1
        }
    }

    // MARK: - Listeners

    private func listenMe(_ uid: String) {
        let l = FS.users.document(uid).addSnapshotListener { [weak self] snap, error in
            Task { @MainActor in
                guard let self else { return }
                if let snap {
                    if snap.exists, let user = try? snap.data(as: AppUser.self) {
                        self.me = user
                        UserCache.shared.put(user)
                        AccountStore.shared.update(AccountStore.shared.currentSlot, user: user, isAnonymous: self.isAnonymous)
                        self.phase = .ready
                    } else if !snap.exists {
                        self.me = nil
                        self.ensureProfileDocument()
                    }
                } else if let error, self.me == nil {
                    self.phase = .failed(error.localizedDescription)
                }
            }
        }
        listeners.append(l)
    }

    @ObservationIgnored private var challengeListeners: [ListenerRegistration] = []

    private func listenChallenges() {
        challengeListeners.forEach { $0.remove() }
        challengeListeners = []
        challenges = []
        for id in [DayClock.weekId(), DayClock.monthId()] {
            let l = FS.db.collection("challenges").document(id).addSnapshotListener { [weak self] snap, _ in
                Task { @MainActor in
                    guard let self else { return }
                    var list = self.challenges.filter { $0.id != id }
                    if let c = try? snap?.data(as: Challenge.self) { list.append(c) }
                    self.challenges = list.sorted { $0.isWeekly && !$1.isWeekly }
                }
            }
            challengeListeners.append(l)
        }
    }

    private func listenTopics() {
        listenChallenges()
        topicsListener?.remove()
        topicsLoaded = false
        today = nil
        topicsListener = FS.db.collection("topics").document(topicDate).addSnapshotListener { [weak self] snap, _ in
            Task { @MainActor in
                guard let self else { return }
                self.today = try? snap?.data(as: DailyTopics.self)
                self.topicsLoaded = true
            }
        }
    }

    private func listenConversations(_ uid: String) {
        let l = FS.conversations
            .whereField("members", arrayContains: uid)
            .order(by: "lastAt", descending: true)
            .limit(to: 100)
            .addSnapshotListener { [weak self] snap, _ in
                Task { @MainActor in
                    guard let self, let snap else { return }
                    self.conversations = snap.documents.compactMap { try? $0.data(as: Conversation.self) }
                }
            }
        listeners.append(l)
    }

    private func listenNotifications(_ uid: String) {
        let l = FS.users.document(uid).collection("notifications")
            .order(by: "createdAt", descending: true)
            .limit(to: 60)
            .addSnapshotListener { [weak self] snap, _ in
                Task { @MainActor in
                    guard let self, let snap else { return }
                    self.notifications = snap.documents.compactMap { try? $0.data(as: AppNotification.self) }
                }
            }
        listeners.append(l)
    }

    private func listenRequests(_ uid: String) {
        let incoming = FS.db.collection("friendRequests")
            .whereField("to", isEqualTo: uid)
            .addSnapshotListener { [weak self] snap, _ in
                Task { @MainActor in
                    guard let self, let snap else { return }
                    self.incomingRequests = snap.documents.compactMap { try? $0.data(as: FriendRequest.self) }
                }
            }
        let outgoing = FS.db.collection("friendRequests")
            .whereField("from", isEqualTo: uid)
            .addSnapshotListener { [weak self] snap, _ in
                Task { @MainActor in
                    guard let self, let snap else { return }
                    self.outgoingRequests = snap.documents.compactMap { try? $0.data(as: FriendRequest.self) }
                }
            }
        listeners.append(incoming)
        listeners.append(outgoing)
    }

    // MARK: - Profile

    static func isValidHandle(_ handle: String) -> Bool {
        handle.range(of: "^[a-z0-9_]{3,20}$", options: .regularExpression) != nil
    }

    /// ハンドルから作るログイン用の疑似メール
    static let pseudoDomain = "users.topick.app"

    static func pseudoEmail(_ handle: String) -> String {
        "\(handle.lowercased())@\(pseudoDomain)"
    }

    static func handle(fromPseudo email: String) -> String? {
        let suffix = "@\(pseudoDomain)"
        guard email.lowercased().hasSuffix(suffix) else { return nil }
        return String(email.lowercased().dropLast(suffix.count))
    }

    /// 本物のメール (復旧用) が登録されているか
    var hasRecoveryEmail: Bool {
        guard let email = accountEmail else { return false }
        return Self.handle(fromPseudo: email) == nil
    }

    @ObservationIgnored private var creatingProfileDoc = false

    /// ログイン済みだがプロフィール文書が無い時: 疑似メールならハンドルから作る。それ以外はログアウト
    private func ensureProfileDocument() {
        guard !deleting else { return }
        guard let user = FirebaseContext.auth.currentUser, let uid else { return }
        guard let email = user.email, let handle = Self.handle(fromPseudo: email) else {
            try? FirebaseContext.auth.signOut()
            return
        }
        guard !creatingProfileDoc else { return }
        creatingProfileDoc = true
        Task {
            defer { creatingProfileDoc = false }
            do {
                try await createProfileDocument(uid: uid, handle: handle)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func createProfileDocument(uid: String, handle: String) async throws {
        let user = AppUser(
            id: nil,
            handle: handle,
            displayName: handle,
            bio: "",
            avatar: nil,
            friends: [],
            createdAt: .now,
            postCount: 0,
            streak: 0,
            lastPostDate: nil,
            doneTopicIds: []
        )
        let batch = FS.db.batch()
        batch.setData(["uid": uid], forDocument: FS.db.collection("handles").document(handle))
        try batch.setData(from: user, forDocument: FS.users.document(uid))
        try await batch.commit()
    }

    func setPrivate(_ isPrivate: Bool) async throws {
        guard let uid else { throw AppError.notSignedIn }
        try await FS.users.document(uid).updateData(["isPrivate": isPrivate])
    }

    func updateProfile(displayName: String, bio: String, avatar: Data?, removeAvatar: Bool) async throws {
        guard let uid else { throw AppError.notSignedIn }
        var data: [String: Any] = [
            "displayName": displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            "bio": String(bio.prefix(160)),
        ]
        if let avatar { data["avatar"] = avatar }
        else if removeAvatar { data["avatar"] = FieldValue.delete() }
        try await FS.users.document(uid).updateData(data)
    }

    // MARK: - Sign up / Sign in

    /// 新規登録直後で、表示名とアイコンの設定がまだ
    var needsDetails = false

    private func detailsKey(_ uid: String) -> String { "pendingDetails.\(uid)" }

    func finishDetails() {
        if let uid { UserDefaults.standard.removeObject(forKey: detailsKey(uid)) }
        withAnimation(.smooth) { needsDetails = false }
    }

    /// ハンドルとパスワードで新規登録
    func signUp(handle raw: String, password: String) async throws {
        let handle = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        guard Self.isValidHandle(handle) else { throw AppError.invalidHandle }
        guard password.count >= 8 else { throw AppError.weakPassword }
        if try await FS.db.collection("handles").document(handle).getDocument().exists {
            throw AppError.handleTaken
        }
        do {
            let result = try await FirebaseContext.auth.createUser(withEmail: Self.pseudoEmail(handle), password: password)
            UserDefaults.standard.set(true, forKey: detailsKey(result.user.uid))
            needsDetails = true
        } catch let error as NSError {
            throw Self.mapAuthError(error)
        }
    }

    /// ハンドル (またはメールアドレス) とパスワードでログイン
    func signIn(identifier raw: String, password: String) async throws {
        var id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.hasPrefix("@") { id.removeFirst() }
        let email = id.contains("@") ? id : Self.pseudoEmail(id)
        let store = AccountStore.shared
        let slot = store.currentSlot
        do {
            let result = try await FirebaseContext.auth.signIn(withEmail: email, password: password)
            // 同じアカウントが既に別の枠にあれば、そちらへ寄せる
            if let other = store.slots.first(where: { $0.id != slot && $0.uid == result.user.uid }) {
                switchAccount(to: other.id)
                if let app = FirebaseContext.app(for: slot) { try? Auth.auth(app: app).signOut() }
                store.remove(slot)
            }
        } catch let error as NSError {
            throw Self.mapAuthError(error)
        }
    }

    /// パスワードの設定 (匿名で作った既存アカウント) または変更
    func setPassword(_ password: String) async throws {
        guard let user = FirebaseContext.auth.currentUser, let me else { throw AppError.notSignedIn }
        guard password.count >= 8 else { throw AppError.weakPassword }
        do {
            if user.isAnonymous {
                let credential = EmailAuthProvider.credential(withEmail: Self.pseudoEmail(me.handle), password: password)
                let result = try await user.link(with: credential)
                isAnonymous = result.user.isAnonymous
                accountEmail = result.user.email
                AccountStore.shared.update(AccountStore.shared.currentSlot, user: me, isAnonymous: isAnonymous)
            } else {
                try await user.updatePassword(to: password)
            }
        } catch let error as NSError {
            throw Self.mapAuthError(error)
        }
    }

    /// 復旧用のメールアドレスを登録 (確認メールのリンクを開くと切り替わる)
    func registerRecoveryEmail(_ raw: String) async throws {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else { throw AppError.missingEmail }
        guard let user = FirebaseContext.auth.currentUser else { throw AppError.notSignedIn }
        guard !user.isAnonymous else { throw AppError.needsPassword }
        do {
            try await user.sendEmailVerification(beforeUpdatingEmail: email)
        } catch let error as NSError {
            throw Self.mapAuthError(error)
        }
    }

    /// パスワード再設定メール (復旧用メールを登録済みのアカウントのみ)
    func sendPasswordReset(email raw: String) async throws {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@"), Self.handle(fromPseudo: email) == nil else { throw AppError.missingEmail }
        do {
            try await FirebaseContext.auth.sendPasswordReset(withEmail: email)
        } catch let error as NSError {
            throw Self.mapAuthError(error)
        }
    }

    /// 確認メール経由でメールが変わった時などに最新の状態を読み直す
    func reloadAuthUser() async {
        guard let user = FirebaseContext.auth.currentUser else { return }
        try? await user.reload()
        accountEmail = FirebaseContext.auth.currentUser?.email
        isAnonymous = FirebaseContext.auth.currentUser?.isAnonymous ?? isAnonymous
    }

    static func mapAuthError(_ error: NSError) -> Error {
        switch error.code {
        case 17007, 17025: return AppError.handleTaken
        case 17026: return AppError.weakPassword
        case 17009, 17011, 17004: return AppError.badCredentials
        case 17010: return AppError.tooManyRequests
        case 17014: return AppError.requiresRecentLogin
        case 17008: return AppError.missingEmail
        default: return error
        }
    }

    /// リンク (ffui.me/topick?u=… / topick://u/…) で開くプロフィールのハンドル
    var linkedHandle: String?

    func receivedURL(_ url: URL) {
        if let handle = ProfileLink.handle(from: url) { linkedHandle = handle }
    }

    /// ログアウト。ほかにアカウントがあればそちらに切り替えてから外す
    func signOut() {
        let store = AccountStore.shared
        let slot = store.currentSlot
        if let other = store.slots.first(where: { $0.id != slot && $0.handle != nil }) {
            switchAccount(to: other.id)
            if let app = FirebaseContext.app(for: slot) { try? Auth.auth(app: app).signOut() }
            store.remove(slot)
        } else {
            try? FirebaseContext.auth.signOut()
            store.update(slot, user: nil, isAnonymous: true)
        }
    }
}

/// 他ユーザーのプロフィールキャッシュ
@MainActor
@Observable
final class UserCache {
    static let shared = UserCache()

    var users: [String: AppUser] = [:]
    @ObservationIgnored private var inflight: Set<String> = []

    func put(_ user: AppUser) {
        guard let id = user.id else { return }
        if users[id] != user { users[id] = user }
    }

    func load(_ id: String, force: Bool = false) async {
        guard !id.isEmpty else { return }
        if !force, users[id] != nil { return }
        if inflight.contains(id) { return }
        inflight.insert(id)
        defer { inflight.remove(id) }
        if let user = try? await FS.users.document(id).getDocument(as: AppUser.self) {
            put(user)
        }
    }

    func load(_ ids: [String]) async {
        let missing = Array(Set(ids.filter { !$0.isEmpty && users[$0] == nil && !inflight.contains($0) }))
        guard !missing.isEmpty else { return }
        for chunk in stride(from: 0, to: missing.count, by: 30).map({ Array(missing[$0..<min($0 + 30, missing.count)]) }) {
            chunk.forEach { inflight.insert($0) }
            if let snap = try? await FS.users.whereField(FieldPath.documentID(), in: chunk).getDocuments() {
                for doc in snap.documents {
                    if let u = try? doc.data(as: AppUser.self) { put(u) }
                }
            }
            chunk.forEach { inflight.remove($0) }
        }
    }

    func user(handle: String) async throws -> AppUser {
        let h = handle.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        let snap = try await FS.db.collection("handles").document(h).getDocument()
        guard let uid = snap.data()?["uid"] as? String else { throw AppError.userNotFound }
        await load(uid, force: true)
        guard let u = users[uid] else { throw AppError.userNotFound }
        return u
    }
}
