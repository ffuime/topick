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
            .confirmationDialog(
                removalTitle,
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                titleVisibility: .visible
            ) {
                Button("ログアウト", role: .destructive) {
                    if let slot = removing {
                        if slot.id == accounts.currentSlot { dismiss() }
                        session.removeAccount(slot.id)
                    }
                    removing = nil
                }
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
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(title: title, action: action) }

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

        func install() {
            guard let window, let coordinator else { return }
            DispatchQueue.main.async {
                guard let bar = Self.findTabBar(in: window) else { return }
                if bar.gestureRecognizers?.contains(where: { $0.name == "topick.longpress" }) == true { return }
                let g = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.pressed(_:)))
                g.name = "topick.longpress"
                g.minimumPressDuration = 0.45
                g.cancelsTouchesInView = false
                bar.addGestureRecognizer(g)
            }
        }

        static func findTabBar(in view: UIView) -> UITabBar? {
            if let bar = view as? UITabBar { return bar }
            for sub in view.subviews {
                if let found = findTabBar(in: sub) { return found }
            }
            return nil
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        let title: String
        var action: () -> Void

        init(title: String, action: @escaping () -> Void) {
            self.title = title
            self.action = action
        }

        @objc func pressed(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let bar = g.view else { return }
            let point = g.location(in: bar)
            if let target = Self.find(label: title, in: bar),
               target.convert(target.bounds, to: bar).insetBy(dx: -6, dy: -6).contains(point) {
                Haptics.success()
                action()
            }
        }

        /// タブボタン (ラベルにタイトルを含むビュー) を探す
        static func find(label: String, in view: UIView) -> UIView? {
            if view.accessibilityLabel?.contains(label) == true, view.bounds.width > 0 { return view }
            for sub in view.subviews {
                if let found = find(label: label, in: sub) { return found }
            }
            return nil
        }
    }
}
