import Foundation
import Observation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

enum SessionPhase: Equatable {
    case loading
    case notConfigured
    case needsProfile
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

    var conversations: [Conversation] = []
    var notifications: [AppNotification] = []
    var incomingRequests: [FriendRequest] = []
    var outgoingRequests: [FriendRequest] = []

    /// 投稿が完了するたびに増える (タイムラインの再読み込み用)
    var feedVersion = 0
    /// メールリンクを開いた時に受け取ったリンク
    var pendingEmailLink: String?

    var unreadMessages: Int {
        guard let uid else { return 0 }
        return conversations.filter { !$0.isHidden(for: uid) }.reduce(0) { $0 + $1.unreadCount(for: uid) }
    }

    var unreadNotifications: Int {
        notifications.filter { !$0.read }.count + incomingRequests.count
    }

    var friends: [String] { me?.friends ?? [] }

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
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in self?.handleAuth(user) }
        }
    }

    private func handleAuth(_ user: User?) {
        guard let user else {
            teardown()
            uid = nil
            me = nil
            phase = .loading
            Task {
                do {
                    _ = try await Auth.auth().signInAnonymously()
                } catch {
                    self.phase = .failed(error.localizedDescription)
                }
            }
            return
        }
        isAnonymous = user.isAnonymous
        accountEmail = user.email
        if uid == user.uid { return }
        teardown()
        uid = user.uid
        phase = .loading
        listenMe(user.uid)
        listenConversations(user.uid)
        listenNotifications(user.uid)
        listenRequests(user.uid)
        listenTopics()
    }

    private func teardown() {
        listeners.forEach { $0.remove() }
        listeners.removeAll()
        topicsListener?.remove()
        topicsListener = nil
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
                        self.phase = .ready
                    } else if !snap.exists {
                        self.me = nil
                        self.phase = .needsProfile
                    }
                } else if let error, self.me == nil {
                    self.phase = .failed(error.localizedDescription)
                }
            }
        }
        listeners.append(l)
    }

    private func listenTopics() {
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

    func createProfile(handle rawHandle: String, displayName: String, avatar: Data?) async throws {
        guard let uid else { throw AppError.notSignedIn }
        let handle = rawHandle.lowercased()
        guard Self.isValidHandle(handle) else { throw AppError.invalidHandle }
        let handleRef = FS.db.collection("handles").document(handle)
        if try await handleRef.getDocument().exists { throw AppError.handleTaken }

        let user = AppUser(
            id: nil,
            handle: handle,
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            bio: "",
            avatar: avatar,
            friends: [],
            createdAt: .now,
            postCount: 0,
            streak: 0,
            lastPostDate: nil,
            doneTopicIds: []
        )
        let batch = FS.db.batch()
        batch.setData(["uid": uid], forDocument: handleRef)
        try batch.setData(from: user, forDocument: FS.users.document(uid))
        try await batch.commit()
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

    // MARK: - Email link

    enum EmailLinkMode {
        /// いまの匿名アカウントにメールを紐づける
        case link
        /// 既存アカウントにログインして引き継ぐ
        case signIn
    }

    func sendEmailLink(to email: String) async throws {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else { throw AppError.missingEmail }
        let settings = ActionCodeSettings()
        let projectID = FirebaseApp.app()?.options.projectID ?? ""
        settings.url = URL(string: "https://\(projectID).firebaseapp.com/finishSignIn")
        settings.handleCodeInApp = true
        settings.setIOSBundleID(Bundle.main.bundleIdentifier ?? "com.ffuime.topick")
        try await Auth.auth().sendSignInLink(toEmail: email, actionCodeSettings: settings)
        UserDefaults.standard.set(email, forKey: "pendingEmail")
    }

    var pendingEmail: String? { UserDefaults.standard.string(forKey: "pendingEmail") }

    func isEmailLink(_ link: String) -> Bool {
        guard FirebaseBootstrap.isConfigured else { return false }
        return Auth.auth().isSignIn(withEmailLink: link.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func completeEmailLink(_ rawLink: String, email rawEmail: String, mode: EmailLinkMode) async throws {
        let link = rawLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else { throw AppError.missingEmail }
        guard Auth.auth().isSignIn(withEmailLink: link) else { throw AppError.invalidLink }

        switch mode {
        case .link:
            guard let user = Auth.auth().currentUser else { throw AppError.notSignedIn }
            let credential = EmailAuthProvider.credential(withEmail: email, link: link)
            do {
                let result = try await user.link(with: credential)
                accountEmail = result.user.email
                isAnonymous = result.user.isAnonymous
            } catch let error as NSError where error.code == 17025 || error.code == 17007 {
                throw AppError.emailInUse
            }
        case .signIn:
            let result = try await Auth.auth().signIn(withEmail: email, link: link)
            accountEmail = result.user.email
            isAnonymous = result.user.isAnonymous
        }
        UserDefaults.standard.removeObject(forKey: "pendingEmail")
        pendingEmailLink = nil
    }

    func receivedURL(_ url: URL) {
        let s = url.absoluteString
        if isEmailLink(s) { pendingEmailLink = s }
    }

    func signOut() {
        try? Auth.auth().signOut()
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
