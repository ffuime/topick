import Foundation
import Observation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

/// いま使っているアカウントの Firebase インスタンス。
/// アカウントごとに別の FirebaseApp を持つことで、ログイン状態を同時に保持して切り替えられる
enum FirebaseContext {
    static var app: FirebaseApp?

    static var auth: Auth {
        if let app { return Auth.auth(app: app) }
        return Auth.auth()
    }

    static var db: Firestore {
        if let app { return Firestore.firestore(app: app) }
        return Firestore.firestore()
    }

    /// アカウント枠ごとの FirebaseApp (既定の枠は FirebaseApp.app())
    static func app(for slot: String) -> FirebaseApp? {
        guard let base = FirebaseApp.app() else { return nil }
        if slot == AccountStore.defaultSlot { return base }
        if let existing = FirebaseApp.app(name: slot) { return existing }
        guard let options = base.options.copy() as? FirebaseOptions else { return nil }
        FirebaseApp.configure(name: slot, options: options)
        return FirebaseApp.app(name: slot)
    }
}

/// 端末に保存されたアカウント枠
struct AccountSlot: Codable, Hashable, Identifiable {
    var id: String
    var uid: String?
    var handle: String?
    var displayName: String?
    var avatar: Data?
    var isAnonymous: Bool?
}

@MainActor
@Observable
final class AccountStore {
    static let shared = AccountStore()
    static let defaultSlot = "default"

    private(set) var slots: [AccountSlot] = []
    private(set) var currentSlot: String = AccountStore.defaultSlot
    private(set) var previousSlot: String?

    private let key = "accountSlots.v1"

    private struct Saved: Codable {
        var slots: [AccountSlot]
        var current: String
        var previous: String?
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            slots = saved.slots
            currentSlot = saved.current
            previousSlot = saved.previous
        }
        if !slots.contains(where: { $0.id == Self.defaultSlot }) {
            slots.insert(AccountSlot(id: Self.defaultSlot), at: 0)
        }
        if !slots.contains(where: { $0.id == currentSlot }) {
            currentSlot = Self.defaultSlot
        }
    }

    var current: AccountSlot? { slots.first { $0.id == currentSlot } }

    /// プロフィールを作成済みのアカウント (切り替え候補)
    var registered: [AccountSlot] { slots.filter { $0.handle != nil || $0.id == currentSlot } }

    func setCurrent(_ slot: String) {
        guard slot != currentSlot else { return }
        previousSlot = currentSlot
        currentSlot = slot
        save()
    }

    func createSlot() -> String {
        let id = "acct" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        slots.append(AccountSlot(id: id))
        save()
        return id
    }

    func remove(_ slot: String) {
        guard slot != Self.defaultSlot else {
            // 既定の枠は消さずに中身だけ空にする
            if let i = slots.firstIndex(where: { $0.id == slot }) { slots[i] = AccountSlot(id: slot) }
            save()
            return
        }
        slots.removeAll { $0.id == slot }
        if previousSlot == slot { previousSlot = nil }
        save()
    }

    func update(_ slot: String, user: AppUser?, isAnonymous: Bool) {
        guard let i = slots.firstIndex(where: { $0.id == slot }) else { return }
        var s = slots[i]
        s.uid = user?.id
        s.handle = user?.handle
        s.displayName = user?.displayName
        s.avatar = user?.avatar
        s.isAnonymous = isAnonymous
        if s != slots[i] {
            slots[i] = s
            save()
        }
    }

    private func save() {
        let saved = Saved(slots: slots, current: currentSlot, previous: previousSlot)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
