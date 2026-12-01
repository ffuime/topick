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
    @State private var removingFriend: String?
    @State private var showQR: ProfileQRSheet.Tab?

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
                    Button {
                        showQR = .scan
                    } label: {
                        Label("QRコードを読み取る", systemImage: "qrcode.viewfinder")
                    }
                    Button {
                        showQR = .mine
                    } label: {
                        Label("自分のQRコード・リンク", systemImage: "qrcode")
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

                Section {
                    if session.friends.isEmpty {
                        Text("まだ友だちがいません").foregroundStyle(.secondary)
                    }
                    ForEach(session.friends, id: \.self) { id in
                        NavigationLink(value: UserRoute(id: id)) {
                            userRow(id)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button {
                                removingFriend = id
                            } label: {
                                Image(systemName: "person.fill.xmark")
                            }
                            .tint(.red)
                            .accessibilityLabel("友だちを解除")
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                removingFriend = id
                            } label: {
                                Label("友だちを解除", systemImage: "person.fill.xmark")
                            }
                        }
                    }
                } header: {
                    Text("友だち (\(session.friends.count))")
                } footer: {
                    if !session.friends.isEmpty {
                        Text("左にスワイプすると友だちを解除できます。")
                    }
                }
            }
            .refreshable {
                await users.load(session.friends)
                for id in session.friends { await users.load(id, force: true) }
            }
            .alert(
                "友だちを解除しますか？",
                isPresented: Binding(get: { removingFriend != nil }, set: { if !$0 { removingFriend = nil } })
            ) {
                Button("解除", role: .destructive) {
                    if let id = removingFriend, let me = session.uid {
                        Haptics.tap()
                        Task { try? await FriendService.remove(friend: id, me: me) }
                    }
                    removingFriend = nil
                }
                Button("キャンセル", role: .cancel) { removingFriend = nil }
            } message: {
                Text("@\(users.users[removingFriend ?? ""]?.handle ?? "") との友だち関係を解除します。")
            }
            .navigationTitle("友だち")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
            .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
            .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
            .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
            .task { await users.load(session.friends + session.outgoingRequests.map(\.to)) }
            .sheet(item: $showQR) { ProfileQRSheet(tab: $0) }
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
    @AppStorage("appearance") private var appearance = 0
    @State private var showPassword = false
    @State private var showRecovery = false
    @State private var confirmSignOut = false
    @State private var showAccounts = false
    @State private var showDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("ハンドル", value: "@\(session.me?.handle ?? "")")
                    if session.isAnonymous {
                        Label("パスワード未設定 (この端末でのみ使えます)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Button("パスワードを設定") { showPassword = true }
                    } else {
                        Button("パスワードを変更") { showPassword = true }
                        if session.hasRecoveryEmail {
                            LabeledContent("復旧用メール", value: session.accountEmail ?? "-")
                        } else {
                            Button("復旧用メールアドレスを登録") { showRecovery = true }
                        }
                    }
                } header: {
                    Text("アカウント")
                } footer: {
                    if session.isAnonymous {
                        Text("パスワードを設定すると、機種変更や再インストールのあとも @\(session.me?.handle ?? "") でログインできます。")
                    } else if !session.hasRecoveryEmail {
                        Text("メールアドレスを登録しておくと、パスワードを忘れた時に再設定できます。")
                    }
                }

                Section {
                    Toggle(isOn: Binding(
                        get: { session.me?.privateAccount ?? false },
                        set: { value in
                            Haptics.tap()
                            Task { try? await session.setPrivate(value) }
                        }
                    )) {
                        Label("非公開アカウント", systemImage: "lock.fill")
                    }
                    .tint(Color.brand)
                    NavigationLink {
                        BlockedUsersView()
                    } label: {
                        Label("ブロック・ミュート", systemImage: "hand.raised.fill")
                    }
                } header: {
                    Text("プライバシー")
                } footer: {
                    Text("非公開にすると、投稿は友だちだけが見られます。「すべて」のタイムラインには出ません。新しい投稿の公開範囲も「友だちのみ」が初期値になります。")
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

                Section("外観") {
                    Picker("外観", selection: $appearance) {
                        Text("システム").tag(0)
                        Text("ライト").tag(1)
                        Text("ダーク").tag(2)
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    NavigationLink {
                        AppInfoView()
                    } label: {
                        LabeledContent {
                            Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                        } label: {
                            Label("アプリ情報", systemImage: "info.circle")
                        }
                    }
                }

                Section {
                    Button("ログアウト", role: .destructive) { confirmSignOut = true }
                }

                Section {
                    Button("アカウントを削除", role: .destructive) { showDelete = true }
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .task { await session.reloadAuthUser() }
            .sheet(isPresented: $showAccounts) { AccountSwitcherSheet() }
            .sheet(isPresented: $showPassword) { PasswordSettingSheet() }
            .sheet(isPresented: $showRecovery) { RecoveryEmailSheet() }
            .sheet(isPresented: $showDelete) { DeleteAccountView() }
            .alert(
                session.isAnonymous ? "パスワード未設定のままログアウトすると、このアカウントには二度とログインできません。" : "ログアウトしますか？",
                isPresented: $confirmSignOut
            ) {
                Button("ログアウト", role: .destructive) {
                    dismiss()
                    session.signOut()
                }
                Button("キャンセル", role: .cancel) {}
            }
        }
    }
}
