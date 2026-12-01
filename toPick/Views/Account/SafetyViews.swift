import SwiftUI

/// ブロック・ミュートしているユーザー
struct BlockedUsersView: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users

    private var blocked: [String] { session.me?.blocked ?? [] }
    private var muted: [String] { session.me?.muted ?? [] }

    var body: some View {
        List {
            Section {
                if blocked.isEmpty {
                    Text("ブロックしているユーザーはいません").foregroundStyle(.secondary)
                }
                ForEach(blocked, id: \.self) { id in
                    row(id) {
                        Button("解除") {
                            guard let me = session.uid else { return }
                            Haptics.tap()
                            Task { try? await FriendService.unblock(id, me: me) }
                        }
                    }
                }
            } header: {
                Text("ブロック")
            } footer: {
                Text("ブロックした相手とは、お互いの投稿が見えなくなり、メッセージや友だち申請も届きません。")
            }

            Section {
                if muted.isEmpty {
                    Text("ミュートしているユーザーはいません").foregroundStyle(.secondary)
                }
                ForEach(muted, id: \.self) { id in
                    row(id) {
                        Button("解除") {
                            guard let me = session.uid else { return }
                            Haptics.tap()
                            Task { try? await FriendService.setMuted(id, false, me: me) }
                        }
                    }
                }
            } header: {
                Text("ミュート")
            } footer: {
                Text("ミュートした相手の投稿は、あなたのタイムラインに出なくなります。相手には知らされません。")
            }
        }
        .navigationTitle("ブロック・ミュート")
        .navigationBarTitleDisplayMode(.inline)
        .task { await users.load(blocked + muted) }
    }

    private func row(_ id: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 12) {
            UserAvatar(id: id, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                UserName(id: id).font(.body.weight(.semibold))
                UserName(id: id, handle: true).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            trailing()
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
    }
}

/// アカウント削除
struct DeleteAccountView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = false
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("投稿・写真", systemImage: "photo.stack")
                    Label("送受信したメッセージ", systemImage: "paperplane")
                    Label("友だち・申請", systemImage: "person.2")
                    Label("コイン・購入したアイテム", systemImage: "dollarsign.circle")
                    Label("プロフィールとハンドル", systemImage: "person.crop.circle")
                } header: {
                    Text("削除されるもの")
                } footer: {
                    Text("@\(session.me?.handle ?? "") のデータはすべて削除され、元に戻せません。メッセージは相手側からも消えます。")
                }

                if !session.isAnonymous {
                    Section {
                        SecureField("パスワード", text: $password)
                            .textContentType(.password)
                    } footer: {
                        Text("本人確認のため、パスワードを入力してください。")
                    }
                }

                if let error {
                    Section {
                        Text(error).foregroundStyle(.red)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        confirm = true
                    } label: {
                        HStack {
                            Spacer()
                            if deleting { ProgressView() } else { Text("アカウントを削除").fontWeight(.bold) }
                            Spacer()
                        }
                    }
                    .disabled(deleting || (!session.isAnonymous && password.isEmpty))
                }
            }
            .navigationTitle("アカウントを削除")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                        .disabled(deleting)
                }
            }
            .interactiveDismissDisabled(deleting)
            .alert("本当に削除しますか？", isPresented: $confirm) {
                Button("削除", role: .destructive) { run() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("この操作は取り消せません。")
            }
        }
    }

    private func run() {
        deleting = true
        error = nil
        Task {
            do {
                try await session.deleteAccount(password: password)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            deleting = false
        }
    }
}
