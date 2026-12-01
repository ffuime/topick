import SwiftUI
import UIKit

/// アカウント切り替えシート (マイページタブの長押し / 設定から)
struct AccountSwitcherSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var accounts = AccountStore.shared
    @State private var removing: AccountSlot?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(accounts.registered) { slot in
                        Button {
                            if slot.id != accounts.currentSlot {
                                Haptics.success()
                                dismiss()
                                session.switchAccount(to: slot.id)
                            }
                        } label: {
                            row(slot)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                removing = slot
                            } label: {
                                Label("ログアウト", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        }
                    }
                } footer: {
                    Text("マイページタブをダブルタップすると、直前のアカウントに切り替わります。")
                }

                Section {
                    Button {
                        dismiss()
                        session.addAccount()
                    } label: {
                        Label("アカウントを追加", systemImage: "plus.circle.fill")
                    }
                }
            }
            .navigationTitle("アカウント")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .alert(
                removalTitle,
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
            ) {
                Button("ログアウト", role: .destructive) {
                    if let slot = removing {
                        if slot.id == accounts.currentSlot { dismiss() }
                        session.removeAccount(slot.id)
                    }
                    removing = nil
                }
                Button("キャンセル", role: .cancel) { removing = nil }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var removalTitle: String {
        guard let slot = removing else { return "" }
        let name = "@\(slot.handle ?? "")"
        if slot.isAnonymous ?? true {
            return "\(name) はメール未連携です。ログアウトすると二度とログインできません。"
        }
        return "\(name) をこの端末からログアウトしますか？"
    }

    private func row(_ slot: AccountSlot) -> some View {
        HStack(spacing: 12) {
            SlotAvatar(slot: slot, size: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.displayName ?? "プロフィール未作成")
                    .font(.body.weight(.semibold))
                if let handle = slot.handle {
                    Text("@\(handle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if slot.id == accounts.currentSlot {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SlotAvatar: View {
    let slot: AccountSlot
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            if let data = slot.avatar, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Circle().fill(Color(.systemGray4))
                Text(String(slot.displayName?.first ?? "?"))
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// タブバーのボタンを長押しした時に呼ぶ (SwiftUI の TabView には長押しの API がないため UIKit で拾う)
struct TabBarLongPress: UIViewRepresentable {
    /// 対象タブのタイトル (タブボタンのアクセシビリティラベルと一致させる)
    let title: String
    /// ラベルで見つからない時に使う、タブバー全幅に対する対象タブの位置 (左端〜右端の割合)
    var fallbackRange: ClosedRange<CGFloat> = 0.52...0.79
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(title: title, range: fallbackRange, action: action) }

    func makeUIView(context: Context) -> InstallerView {
        let v = InstallerView()
        v.coordinator = context.coordinator
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ uiView: InstallerView, context: Context) {
        context.coordinator.action = action
        uiView.install()
    }

    final class InstallerView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            install()
        }

        /// ウィンドウ全体に長押しを付け、タブバー上で押された時だけ反応させる
        func install() {
            guard let window, let coordinator else { return }
            // 画面の作り直しで古いコーディネーターが消えていたら付け直す
            if let existing = window.gestureRecognizers?.first(where: { $0.name == "topick.tablongpress" }) {
                if existing.delegate === coordinator { return }
                window.removeGestureRecognizer(existing)
            }
            let g = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.pressed(_:)))
            g.name = "topick.tablongpress"
            g.minimumPressDuration = 0.45
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.delegate = coordinator
            window.addGestureRecognizer(g)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let title: String
        let range: ClosedRange<CGFloat>
        var action: () -> Void

        init(title: String, range: ClosedRange<CGFloat>, action: @escaping () -> Void) {
            self.title = title
            self.range = range
            self.action = action
        }

        nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        @objc func pressed(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let window = g.view else { return }
            guard let bar = Self.findTabBar(in: window), !bar.isHidden, bar.alpha > 0.01 else { return }
            let point = g.location(in: bar)
            guard bar.bounds.insetBy(dx: 0, dy: -12).contains(point) else { return }

            let hit: Bool
            if let target = Self.find(label: title, in: bar) {
                hit = target.convert(target.bounds, to: bar).insetBy(dx: -8, dy: -8).contains(point)
            } else {
                let ratio = point.x / max(bar.bounds.width, 1)
                hit = range.contains(ratio)
            }
            if hit {
                Haptics.success()
                action()
            }
        }

        static func findTabBar(in view: UIView) -> UITabBar? {
            if let bar = view as? UITabBar, bar.window != nil { return bar }
            for sub in view.subviews {
                if let found = findTabBar(in: sub) { return found }
            }
            return nil
        }

        /// タブボタン (ラベルにタイトルを含むビュー) を探す
        static func find(label: String, in view: UIView) -> UIView? {
            if view.accessibilityLabel?.contains(label) == true, view.bounds.width > 0, view.bounds.width < 300 { return view }
            for sub in view.subviews {
                if let found = find(label: label, in: sub) { return found }
            }
            return nil
        }
    }
}
