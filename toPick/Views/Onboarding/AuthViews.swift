import SwiftUI

/// 起動時 (未ログイン) の画面: ログイン / 新規登録
struct WelcomeView: View {
    @Environment(SessionStore.self) private var session
    @State private var route: Route?

    enum Route: String, Identifiable {
        case signUp, signIn
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 16) {
                    LogoView()
                        .frame(width: 190)
                    Text("毎日配られるお題を、みんなで撮ろう。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: 12) {
                    Button {
                        route = .signUp
                    } label: {
                        Text("新規登録")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.brandFill)

                    Button {
                        route = .signIn
                    } label: {
                        Text("ログイン")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.glass)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .toolbar {
                if session.canCancelAddingAccount {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル", systemImage: "xmark") {
                            session.cancelAddingAccount()
                        }
                    }
                }
            }
            .navigationDestination(item: $route) { route in
                switch route {
                case .signUp: SignUpView()
                case .signIn: SignInView()
                }
            }
        }
    }
}

/// 新規登録: ハンドルとパスワードだけ
struct SignUpView: View {
    @Environment(SessionStore.self) private var session
    @State private var handle = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var working = false
    @State private var errorMessage: String?
    @FocusState private var focus: Field?

    enum Field { case handle, password, confirm }

    private var canSubmit: Bool {
        SessionStore.isValidHandle(handle) && password.count >= 8 && !confirm.isEmpty && !working
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 2) {
                    Text("@").foregroundStyle(.secondary)
                    TextField("handle", text: $handle)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .focused($focus, equals: .handle)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .onChange(of: handle) { _, new in
                            let filtered = String(new.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(20))
                            if filtered != new { handle = filtered }
                        }
                }
            } header: {
                Text("ハンドル")
            } footer: {
                Text("半角英小文字・数字・_ の3〜20文字。あとから変更できません。")
            }

            Section {
                SecureField("8文字以上", text: $password)
                    .textContentType(.newPassword)
                    .focused($focus, equals: .password)
                    .submitLabel(.next)
                    .onSubmit { focus = .confirm }
                SecureField("もう一度入力", text: $confirm)
                    .textContentType(.newPassword)
                    .focused($focus, equals: .confirm)
                    .submitLabel(.go)
                    .onSubmit { submit() }
            } header: {
                Text("パスワード")
            } footer: {
                Text("表示名とアイコンは、登録のあとで設定します。")
            }

            Section {
                Button {
                    submit()
                } label: {
                    HStack {
                        Spacer()
                        if working { ProgressView() } else { Text("登録する").bold() }
                        Spacer()
                    }
                }
                .disabled(!canSubmit)
            }
        }
        .navigationTitle("新規登録")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focus = .handle }
        .alert("登録できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func submit() {
        guard canSubmit else { return }
        guard password == confirm else {
            errorMessage = AppError.passwordMismatch.localizedDescription
            return
        }
        working = true
        Task {
            do {
                try await session.signUp(handle: handle, password: password)
                Haptics.success()
            } catch {
                errorMessage = error.localizedDescription
            }
            working = false
        }
    }
}

/// ログイン: ハンドル (または登録済みメール) とパスワード
struct SignInView: View {
    @Environment(SessionStore.self) private var session
    @State private var identifier = ""
    @State private var password = ""
    @State private var working = false
    @State private var errorMessage: String?
    @State private var showReset = false
    @FocusState private var focus: Field?

    enum Field { case id, password }

    var body: some View {
        Form {
            Section {
                TextField("ハンドル または メールアドレス", text: $identifier)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.emailAddress)
                    .focused($focus, equals: .id)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                SecureField("パスワード", text: $password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { submit() }
            } footer: {
                Text("復旧用のメールアドレスを登録したアカウントは、メールアドレスでログインします。")
            }

            Section {
                Button {
                    submit()
                } label: {
                    HStack {
                        Spacer()
                        if working { ProgressView() } else { Text("ログイン").bold() }
                        Spacer()
                    }
                }
                .disabled(identifier.isEmpty || password.isEmpty || working)
            }

            Section {
                Button("パスワードを忘れた") { showReset = true }
                    .font(.footnote)
            }
        }
        .navigationTitle("ログイン")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focus = .id }
        .alert("ログインできませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sheet(isPresented: $showReset) {
            PasswordResetSheet()
        }
    }

    private func submit() {
        guard !identifier.isEmpty, !password.isEmpty, !working else { return }
        working = true
        Task {
            do {
                try await session.signIn(identifier: identifier, password: password)
                Haptics.success()
            } catch {
                errorMessage = error.localizedDescription
            }
            working = false
        }
    }
}

struct PasswordResetSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var working = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("登録したメールアドレス", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("再設定メールを送る") { send() }
                        .disabled(email.isEmpty || working)
                } footer: {
                    Text("復旧用のメールアドレスを登録していないアカウントは、パスワードを再設定できません。")
                }
            }
            .navigationTitle("パスワードの再設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .alert("お知らせ", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
        }
        .presentationDetents([.medium])
    }

    private func send() {
        working = true
        Task {
            do {
                try await session.sendPasswordReset(email: email)
                message = "\(email) に再設定用のメールを送りました。"
            } catch {
                message = error.localizedDescription
            }
            working = false
        }
    }
}

/// 登録直後: 表示名とアイコン
struct ProfileDetailsView: View {
    @Environment(SessionStore.self) private var session
    @State private var displayName = ""
    @State private var avatar: Data?
    @State private var saving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 8) {
                        Text("ようこそ！")
                            .font(.largeTitle.weight(.heavy))
                        Text("@\(session.me?.handle ?? "") として登録しました。\n表示名とアイコンを設定しましょう。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 30)

                    AvatarPicker(avatar: $avatar, fallbackName: displayName.isEmpty ? (session.me?.handle ?? "?") : displayName)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("表示名").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        TextField("例: とぴっく太郎", text: $displayName)
                            .textContentType(.nickname)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .padding(.horizontal, 24)

                    Button {
                        save()
                    } label: {
                        Group {
                            if saving { ProgressView().tint(.white) } else { Text("はじめる").font(.headline) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.brandFill)
                    .disabled(saving || displayName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .padding(.horizontal, 24)
                }
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("あとで") { session.finishDetails() }
                }
            }
            .alert("保存できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func save() {
        saving = true
        Task {
            do {
                try await session.updateProfile(displayName: displayName, bio: "", avatar: avatar, removeAvatar: false)
                Haptics.success()
                session.finishDetails()
            } catch {
                errorMessage = error.localizedDescription
            }
            saving = false
        }
    }
}

/// 既存アカウントのパスワード設定 / 変更
struct PasswordSettingSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = ""
    @State private var working = false
    @State private var errorMessage: String?
    @State private var done = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("8文字以上", text: $password)
                        .textContentType(.newPassword)
                    SecureField("もう一度入力", text: $confirm)
                        .textContentType(.newPassword)
                } footer: {
                    if session.isAnonymous {
                        Text("設定すると、@\(session.me?.handle ?? "") とこのパスワードで、ほかの端末からもログインできます。")
                    }
                }
                Section {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            Spacer()
                            if working { ProgressView() } else { Text("保存").bold() }
                            Spacer()
                        }
                    }
                    .disabled(password.count < 8 || confirm.isEmpty || working)
                }
            }
            .navigationTitle(session.isAnonymous ? "パスワードを設定" : "パスワードを変更")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .alert("保存できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
            .alert("パスワードを保存しました", isPresented: $done) {
                Button("OK") { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submit() {
        guard password == confirm else {
            errorMessage = AppError.passwordMismatch.localizedDescription
            return
        }
        working = true
        Task {
            do {
                try await session.setPassword(password)
                Haptics.success()
                done = true
            } catch {
                errorMessage = error.localizedDescription
            }
            working = false
        }
    }
}

/// 復旧用メールアドレスの登録
struct RecoveryEmailSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var working = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("メールアドレス", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("確認メールを送る") { send() }
                        .disabled(email.isEmpty || working)
                } footer: {
                    Text("届いたメールのリンクを開くと登録が完了します。登録後は、このメールアドレスとパスワードでログインし、パスワードを忘れた時に再設定できます。")
                }
            }
            .navigationTitle("復旧用メールアドレス")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .alert("お知らせ", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
        }
        .presentationDetents([.medium])
    }

    private func send() {
        working = true
        Task {
            do {
                try await session.registerRecoveryEmail(email)
                message = "\(email) に確認メールを送りました。リンクを開いたあと、設定画面を開き直すと反映されます。"
            } catch {
                message = error.localizedDescription
            }
            working = false
        }
    }
}
