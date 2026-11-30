import SwiftUI
import PhotosUI

// MARK: - Avatar picker

struct CropSource: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct AvatarPicker: View {
    @Binding var avatar: Data?
    var fallbackName: String
    @State private var item: PhotosPickerItem?
    @State private var cropSource: CropSource?

    var body: some View {
        PhotosPicker(selection: $item, matching: .images) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let avatar, let img = UIImage(data: avatar) {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else {
                        ZStack {
                            Circle().fill(Color(.systemGray5))
                            Text(String(fallbackName.first ?? "?"))
                                .font(.system(size: 40, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 110, height: 110)
                .clipShape(Circle())

                Image(systemName: "camera.circle.fill")
                    .font(.system(size: 32))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color(.systemBackground), Color.primary)
            }
        }
        .buttonStyle(.plain)
        .onChange(of: item) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    // 巨大な画像は先に縮めておく (切り抜き操作を軽くするため)
                    cropSource = CropSource(image: ImageCodec.resize(img, maxSide: 2400))
                }
                item = nil
            }
        }
        .fullScreenCover(item: $cropSource) { source in
            AvatarCropView(image: source.image) { cropped in
                if let jpeg = try? ImageCodec.avatar(cropped) {
                    avatar = jpeg
                }
            }
        }
    }
}

/// ピンチで拡大・ドラッグで移動して、円形に切り抜く
struct AvatarCropView: View {
    let image: UIImage
    let onDone: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var side: CGFloat = 1

    private let maxScale: CGFloat = 6

    private func baseScale(_ side: CGFloat) -> CGFloat {
        max(side / max(image.size.width, 1), side / max(image.size.height, 1))
    }

    private func clamped(_ proposed: CGSize, scale: CGFloat, side: CGFloat) -> CGSize {
        let s = baseScale(side) * scale
        let maxX = max(0, (image.size.width * s - side) / 2)
        let maxY = max(0, (image.size.height * s - side) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let side = max(min(geo.size.width, geo.size.height) - 40, 1)
                let s = baseScale(side) * scale

                ZStack {
                    Color.black
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: image.size.width * s, height: image.size.height * s)
                        .offset(offset)
                    CropMask(side: side)
                        .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
                        .allowsHitTesting(false)
                    Circle()
                        .stroke(.white.opacity(0.9), lineWidth: 1.5)
                        .frame(width: side, height: side)
                        .allowsHitTesting(false)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    SimultaneousGesture(
                        MagnifyGesture()
                            .onChanged { value in
                                scale = min(max(lastScale * value.magnification, 1), maxScale)
                                offset = clamped(offset, scale: scale, side: side)
                            }
                            .onEnded { _ in
                                lastScale = scale
                                lastOffset = offset
                            },
                        DragGesture()
                            .onChanged { value in
                                let proposed = CGSize(
                                    width: lastOffset.width + value.translation.width,
                                    height: lastOffset.height + value.translation.height
                                )
                                offset = clamped(proposed, scale: scale, side: side)
                            }
                            .onEnded { _ in
                                lastOffset = offset
                            }
                    )
                )
                .onTapGesture(count: 2) {
                    withAnimation(.smooth) {
                        scale = scale > 1.01 ? 1 : 2
                        lastScale = scale
                        offset = clamped(offset, scale: scale, side: side)
                        lastOffset = offset
                    }
                }
                .onAppear { self.side = side }
                .onChange(of: geo.size) { self.side = side }
            }
            .ignoresSafeArea(edges: .bottom)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
            .navigationTitle("切り抜き")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了", systemImage: "checkmark") {
                        onDone(cropped())
                        dismiss()
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Text("ピンチで拡大・ドラッグで位置を調整")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func cropped() -> UIImage {
        let s = baseScale(side) * scale
        let w = image.size.width, h = image.size.height
        let originX = ((w * s - side) / 2 - offset.width) / s
        let originY = ((h * s - side) / 2 - offset.height) / s
        let cropSide = side / s
        let out: CGFloat = 640
        let k = out / cropSide
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: out, height: out), format: format).image { _ in
            image.draw(in: CGRect(x: -originX * k, y: -originY * k, width: w * k, height: h * k))
        }
    }
}

/// 画面全体から中央の円をくり抜いた形
struct CropMask: Shape {
    let side: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addEllipse(in: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side))
        return p
    }
}

// MARK: - Onboarding

struct ProfileSetupView: View {
    @Environment(SessionStore.self) private var session
    @State private var displayName = ""
    @State private var handle = ""
    @State private var avatar: Data?
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var showRestore = false

    private var handleValid: Bool { SessionStore.isValidHandle(handle.lowercased()) }
    private var canSave: Bool { handleValid && !displayName.trimmingCharacters(in: .whitespaces).isEmpty && !saving }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 12) {
                        LogoView().frame(width: 150)
                        Text("毎日配られるお題を、みんなで撮ろう。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 30)

                    AvatarPicker(avatar: $avatar, fallbackName: displayName)

                    VStack(spacing: 14) {
                        field(title: "表示名") {
                            TextField("例: とぴっく太郎", text: $displayName)
                                .textContentType(.nickname)
                        }
                        field(title: "ハンドル") {
                            HStack(spacing: 2) {
                                Text("@").foregroundStyle(.secondary)
                                TextField("topick_taro", text: $handle)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.asciiCapable)
                                    .onChange(of: handle) { _, new in
                                        let filtered = String(new.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(20))
                                        if filtered != new { handle = filtered }
                                    }
                            }
                        }
                        Text("ハンドルは半角英小文字・数字・_ の3〜20文字。あとから変更できません。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 24)

                    Button {
                        save()
                    } label: {
                        Group {
                            if saving { ProgressView() } else { Text("はじめる").font(.headline) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.primaryFill)
                    .disabled(!canSave)
                    .padding(.horizontal, 24)

                    Button("別の端末のアカウントを引き継ぐ") { showRestore = true }
                        .font(.footnote)
                }
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .alert("登録できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
            .sheet(isPresented: $showRestore) {
                EmailLinkView(initialLink: "", forceMode: .signIn)
            }
            .toolbar {
                // アカウント追加の途中なら、元のアカウントに戻れる
                if session.canCancelAddingAccount {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル", systemImage: "xmark") {
                            session.cancelAddingAccount()
                        }
                    }
                }
            }
        }
    }

    private func field<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func save() {
        saving = true
        Task {
            do {
                try await session.createProfile(handle: handle, displayName: displayName, avatar: avatar)
            } catch {
                errorMessage = error.localizedDescription
            }
            saving = false
        }
    }
}

// MARK: - Edit profile

struct EditProfileView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var displayName = ""
    @State private var bio = ""
    @State private var avatar: Data?
    @State private var avatarChanged = false
    @State private var saving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        AvatarPicker(avatar: $avatar, fallbackName: displayName)
                            .onChange(of: avatar) { avatarChanged = true }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                    if avatar != nil {
                        Button("アイコンを削除", role: .destructive) {
                            avatar = nil
                        }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    }
                }
                Section("表示名") {
                    TextField("表示名", text: $displayName)
                }
                Section {
                    TextField("ひとこと", text: $bio, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("自己紹介")
                } footer: {
                    Text("\(bio.count)/160")
                }
                Section("ハンドル") {
                    Text("@\(session.me?.handle ?? "")").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("プロフィールを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", systemImage: "checkmark") { save() }
                        .disabled(displayName.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
            .alert("保存できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .onAppear {
            displayName = session.me?.displayName ?? ""
            bio = session.me?.bio ?? ""
            avatar = session.me?.avatar
            avatarChanged = false
        }
    }

    private func save() {
        saving = true
        Task {
            do {
                try await session.updateProfile(
                    displayName: displayName,
                    bio: bio,
                    avatar: avatarChanged ? avatar : nil,
                    removeAvatar: avatarChanged && avatar == nil
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            saving = false
        }
    }
}

// MARK: - Friends

struct FriendsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var found: AppUser?
    @State private var searchError: String?
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("@").foregroundStyle(.secondary)
                        TextField("ハンドルで検索", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { search() }
                        if searching { ProgressView() }
                        Button("検索") { search() }
                            .disabled(query.isEmpty)
                    }
                    if let found {
                        NavigationLink(value: UserRoute(id: found.uid)) {
                            userRow(found.uid)
                        }
                    } else if let searchError {
                        Text(searchError).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("友だちを探す")
                } footer: {
                    if let me = session.me {
                        Text("あなたのハンドル: @\(me.handle)")
                    }
                }

                if !session.incomingRequests.isEmpty {
                    Section("届いた申請") {
                        ForEach(session.incomingRequests) { FriendRequestRow(request: $0) }
                    }
                }

                if !session.outgoingRequests.isEmpty {
                    Section("送った申請") {
                        ForEach(session.outgoingRequests) { req in
                            HStack {
                                userRow(req.to)
                                Spacer()
                                Button("取り消す") {
                                    Task { await FriendService.cancelRequest(from: req.from, to: req.to) }
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                Section("友だち (\(session.friends.count))") {
                    if session.friends.isEmpty {
                        Text("まだ友だちがいません").foregroundStyle(.secondary)
                    }
                    ForEach(session.friends, id: \.self) { id in
                        NavigationLink(value: UserRoute(id: id)) {
                            userRow(id)
                        }
                    }
                }
            }
            .navigationTitle("友だち")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
            .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
            .task { await users.load(session.friends + session.outgoingRequests.map(\.to)) }
        }
    }

    private func userRow(_ id: String) -> some View {
        HStack(spacing: 12) {
            UserAvatar(id: id, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                UserName(id: id).font(.subheadline.weight(.semibold))
                UserName(id: id, handle: true).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        found = nil
        searchError = nil
        Task {
            do {
                found = try await users.user(handle: q)
            } catch {
                searchError = "@\(q) は見つかりませんでした"
            }
            searching = false
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var showLink = false
    @State private var showRestore = false
    @State private var confirmSignOut = false
    @State private var showAccounts = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if session.isAnonymous {
                        Label("メール未連携 (この端末のみ)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Button("メールアドレスを連携する") { showLink = true }
                    } else {
                        LabeledContent("メールアドレス", value: session.accountEmail ?? "-")
                    }
                } header: {
                    Text("アカウント")
                } footer: {
                    if session.isAnonymous {
                        Text("メールを連携すると、機種変更や再インストール後もアカウントを引き継げます。")
                    }
                }

                Section {
                    Button {
                        showAccounts = true
                    } label: {
                        Label("アカウントを切り替え・追加", systemImage: "person.2.crop.square.stack.fill")
                    }
                } footer: {
                    Text("マイページタブの長押しでも開けます。ダブルタップで直前のアカウントに切り替わります。")
                }

                Section {
                    Button("別の端末のアカウントを引き継ぐ") { showRestore = true }
                } footer: {
                    Text("いまのアカウント枠で、メールを連携済みのアカウントにログインし直します。")
                }

                Section {
                    LabeledContent("バージョン", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                    LabeledContent("ビルド", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-")
                }

                Section {
                    Button("ログアウト", role: .destructive) { confirmSignOut = true }
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .sheet(isPresented: $showAccounts) { AccountSwitcherSheet() }
            .sheet(isPresented: $showLink) { EmailLinkView(initialLink: "", forceMode: .link) }
            .sheet(isPresented: $showRestore) { EmailLinkView(initialLink: "", forceMode: .signIn) }
            .confirmationDialog(
                session.isAnonymous ? "メール未連携のままログアウトすると、このアカウントには二度とログインできません。" : "ログアウトしますか？",
                isPresented: $confirmSignOut,
                titleVisibility: .visible
            ) {
                Button("ログアウト", role: .destructive) {
                    dismiss()
                    session.signOut()
                }
            }
        }
    }
}

// MARK: - Email link

struct EmailLinkView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    var initialLink: String
    var forceMode: SessionStore.EmailLinkMode? = nil

    @State private var mode: SessionStore.EmailLinkMode = .link
    @State private var email = ""
    @State private var link = ""
    @State private var sent = false
    @State private var working = false
    @State private var errorMessage: String?
    @State private var done = false

    var body: some View {
        NavigationStack {
            Form {
                if forceMode == nil {
                    Section {
                        Picker("操作", selection: $mode) {
                            Text("この端末に連携").tag(SessionStore.EmailLinkMode.link)
                            Text("引き継いでログイン").tag(SessionStore.EmailLinkMode.signIn)
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Section {
                    TextField("メールアドレス", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(sent ? "リンクを再送信" : "ログイン用リンクを送信") { sendLink() }
                        .disabled(email.isEmpty || working)
                } header: {
                    Text("1. メールアドレス")
                } footer: {
                    if sent { Text("\(email) にリンクを送信しました。") }
                }

                Section {
                    TextField("https://…", text: $link, axis: .vertical)
                        .lineLimit(1...4)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                    PasteButton(payloadType: String.self) { strings in
                        if let s = strings.first { link = s }
                    }
                    .labelStyle(.titleAndIcon)
                } header: {
                    Text("2. メールのリンクを貼り付け")
                } footer: {
                    Text("届いたメールのリンクを長押しして「リンクをコピー」し、ここに貼り付けてください。")
                }

                Section {
                    Button {
                        complete()
                    } label: {
                        HStack {
                            Spacer()
                            if working { ProgressView() } else { Text(mode == .link ? "連携する" : "ログインする").bold() }
                            Spacer()
                        }
                    }
                    .disabled(link.isEmpty || email.isEmpty || working)
                }
            }
            .navigationTitle(mode == .link ? "メールを連携" : "アカウントを引き継ぐ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .alert("エラー", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
            .alert(mode == .link ? "連携しました" : "ログインしました", isPresented: $done) {
                Button("OK") { dismiss() }
            }
        }
        .onAppear {
            if let forceMode { mode = forceMode }
            if link.isEmpty { link = initialLink }
            if email.isEmpty { email = session.pendingEmail ?? "" }
        }
    }

    private func sendLink() {
        working = true
        Task {
            do {
                try await session.sendEmailLink(to: email)
                sent = true
            } catch {
                errorMessage = error.localizedDescription
            }
            working = false
        }
    }

    private func complete() {
        working = true
        Task {
            do {
                try await session.completeEmailLink(link, email: email, mode: mode)
                Haptics.success()
                done = true
            } catch {
                errorMessage = error.localizedDescription
            }
            working = false
        }
    }
}
