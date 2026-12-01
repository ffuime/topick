import SwiftUI
import Photos

struct PostCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @Binding var post: Post
    var onDelete: () -> Void = {}

    @AppStorage("recentReactions") private var recentRaw = ""
    @State private var overlayHidden = false
    @State private var pressTask: Task<Void, Never>?
    @State private var showComments = false
    @State private var showSend = false
    @State private var showReactions = false
    @State private var reportMessage: String?
    @State private var confirmDelete = false
    @State private var infoMessage: String?
    @State private var zoom: CGFloat = 1
    @State private var zoomAnchor: UnitPoint = .center
    @State private var burst: String?
    @State private var burstToken = 0
    /// 拡大した時に読み込む原寸画像
    @State private var fullImage: UIImage?
    @State private var loadingFull = false

    private var image: UIImage? {
        fullImage ?? ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.displayData)
    }

    private var myReaction: String? {
        guard let uid = session.uid else { return nil }
        return post.reactions[uid]
    }

    private var isMine: Bool { post.authorId == session.uid }

    /// 直前に使ったリアクション (なければハート)
    private var lastReaction: String {
        recentRaw.split(separator: " ").first.map(String.init) ?? "❤️"
    }

    private var zooming: Bool { zoom > 1.01 }
    private var hidden: Bool { overlayHidden || zooming }

    var body: some View {
        PhotoFrame(image: image)
            // ピンチで拡大 (写真の枠の中だけで拡大する)
            .scaleEffect(zoom, anchor: zoomAnchor)
            .overlay {
                LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                    .opacity(hidden ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                header
                    .padding(12)
                    .hideable(hidden, anchor: .topLeading)
            }
            .overlay {
                if !post.caption.isEmpty {
                    CaptionText(text: post.caption)
                        .offset(y: 56)
                        .hideable(hidden, anchor: .center)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if post.showTag, let title = post.topicTitle {
                    Group {
                        if let topicId = post.topicId {
                            // タップで同じトピックの写真一覧へ
                            NavigationLink(value: TopicRoute(id: topicId, title: title, difficulty: post.topicDifficulty)) {
                                TopicTag(title: title, style: TagStyle.from(post.tagStyle))
                            }
                            .buttonStyle(.plain)
                        } else {
                            TopicTag(title: title, style: TagStyle.from(post.tagStyle))
                        }
                    }
                    .padding(.leading, 16)
                    .padding(.bottom, 44)
                    .padding(.trailing, 76)
                    .hideable(hidden, anchor: .bottomLeading)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                actions
                    .padding(12)
                    .hideable(hidden, anchor: .bottomTrailing)
            }
            .overlay {
                // ダブルタップした時のリアクション演出
                if let burst {
                    if let kind = SuperReaction.from(burst) {
                        // スーパーリアクションは大きく弾ける
                        SuperBurst(kind: kind)
                            .transition(.asymmetric(insertion: .identity, removal: .scale(scale: 1.3).combined(with: .opacity)))
                            .id(burstToken)
                    } else {
                        Text(burst)
                            .font(.system(size: 110))
                            .shadow(color: .black.opacity(0.3), radius: 12)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.3).combined(with: .opacity),
                                removal: .scale(scale: 1.4).combined(with: .opacity)
                            ))
                            .id(burstToken)
                            .allowsHitTesting(false)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .onTapGesture(count: 2) {
                quickReact()
            }
            .onLongPressGesture(minimumDuration: 600, maximumDistance: 12) {
            } onPressingChanged: { pressing in
                pressTask?.cancel()
                if pressing {
                    pressTask = Task {
                        try? await Task.sleep(for: .milliseconds(220))
                        guard !Task.isCancelled else { return }
                        Haptics.soft()
                        withAnimation(.smooth(duration: 0.28)) { overlayHidden = true }
                    }
                } else {
                    withAnimation(.smooth(duration: 0.28)) { overlayHidden = false }
                }
            }
            // 指を離すと元に戻る
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if !zooming {
                            zoomAnchor = value.startAnchor
                            loadFullImage()
                        }
                        zoom = min(max(value.magnification, 1), 4)
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) { zoom = 1 }
                    }
            )
            .padding(.horizontal, 10)
            .sheet(isPresented: $showComments) {
                CommentsSheet(post: $post)
            }
            .sheet(isPresented: $showSend) {
                SendPostSheet(post: post)
            }
            .alert("ご報告ありがとうございます", isPresented: Binding(get: { reportMessage != nil }, set: { if !$0 { reportMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(reportMessage ?? "")
            }
            .alert(infoMessage ?? "", isPresented: Binding(get: { infoMessage != nil }, set: { if !$0 { infoMessage = nil } })) {
                Button("OK") {}
            }
            .alert("この投稿を削除しますか？", isPresented: $confirmDelete) {
                Button("削除", role: .destructive) {
                    Task {
                        if let id = post.id { try? await PostService.delete(postId: id, authorId: post.authorId) }
                        onDelete()
                    }
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("削除した投稿は元に戻せません。")
            }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            NavigationLink(value: UserRoute(id: post.authorId)) {
                UserAvatar(id: post.authorId, size: 38)
                    .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                NavigationLink(value: UserRoute(id: post.authorId)) {
                    HStack(spacing: 4) {
                        UserName(id: post.authorId)
                            .font(.subheadline.weight(.bold))
                        if users.users[post.authorId]?.privateAccount == true {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 10, weight: .bold))
                                .accessibilityLabel("非公開アカウント")
                        }
                    }
                }
                .buttonStyle(.plain)

                HStack(spacing: 3) {
                    NavigationLink(value: UserRoute(id: post.authorId)) {
                        UserName(id: post.authorId, handle: true)
                    }
                    .buttonStyle(.plain)
                    if post.postVisibility != .public {
                        Image(systemName: post.postVisibility.symbol)
                            .font(.system(size: 9))
                            .opacity(0.85)
                            .accessibilityLabel(post.postVisibility.label)
                    }
                    if !post.withIds.isEmpty {
                        Text("/ with")
                            .opacity(0.8)
                        ForEach(post.withIds, id: \.self) { id in
                            NavigationLink(value: UserRoute(id: id)) {
                                UserName(id: id, handle: true)
                                    .fontWeight(.semibold)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .font(.caption)
                .lineLimit(1)
            }
            .foregroundStyle(.white)
            .overlayShadow()

            Spacer(minLength: 4)

            Menu {
                if isMine {
                    Button {
                        saveToPhotos()
                    } label: {
                        Label("写真に保存", systemImage: "square.and.arrow.down")
                    }
                    Divider()
                    Picker(selection: Binding(get: { post.postVisibility }, set: { setVisibility($0) })) {
                        ForEach(PostVisibility.allCases) { v in
                            Label(v.label, systemImage: v.symbol).tag(v)
                        }
                    } label: {
                        Label("公開範囲", systemImage: post.postVisibility.symbol)
                    }
                    .pickerStyle(.menu)
                    Divider()
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("投稿を削除", systemImage: "trash")
                    }
                } else {
                    Button {
                        report("inappropriate")
                    } label: {
                        Label("この投稿を通報", systemImage: "exclamationmark.bubble.fill")
                    }
                    Button {
                        report("offTopic")
                    } label: {
                        Label("トピックに即していない", systemImage: "questionmark.video.fill")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
                    .overlayShadow()
            }
        }
    }

    private func report(_ reason: String) {
        guard let id = post.id, let uid = session.uid else { return }
        Task { await PostService.report(postId: id, uid: uid, reason: reason) }
        reportMessage = reason == "offTopic"
            ? "トピックに即していない投稿として報告しました。"
            : "この投稿を通報しました。内容を確認します。"
    }

    private func loadFullImage() {
        guard fullImage == nil, !loadingFull else { return }
        loadingFull = true
        Task {
            if let img = await PostService.fullImage(of: post) { fullImage = img }
            loadingFull = false
        }
    }

    private func saveToPhotos() {
        Task {
            let full = await PostService.fullImage(of: post)
            guard let image = full ?? image else {
                infoMessage = "保存できませんでした"
                return
            }
            do {
                try await PhotoSaver.save(image)
                Haptics.success()
                infoMessage = "写真に保存しました"
            } catch {
                infoMessage = "保存できませんでした。設定アプリで写真へのアクセスを許可してください。"
            }
        }
    }

    private func setVisibility(_ v: PostVisibility) {
        guard let id = post.id, let me = session.me, v != post.postVisibility else { return }
        let old = post.visibility
        let oldAllowed = post.allowedIds
        withAnimation(.snappy) {
            post.visibility = v.rawValue
            post.allowedIds = v.allowedIds(uid: me.uid, friends: me.friends)
        }
        Haptics.tap()
        Task {
            do {
                try await PostService.setVisibility(postId: id, v, uid: me.uid, friends: me.friends)
            } catch {
                post.visibility = old
                post.allowedIds = oldAllowed
                infoMessage = "公開範囲を変更できませんでした"
            }
        }
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                // タップで選ぶ / 長押しで直前のリアクション
                OverlayButton(
                    symbol: myReaction == nil ? "heart.fill" : nil,
                    emoji: myReaction,
                    action: {
                        Haptics.tap()
                        showReactions = true
                    },
                    longPressAction: { quickReact() }
                )
                .sheet(isPresented: $showReactions) {
                    ReactionSheet(reactions: post.reactions, current: myReaction, allowSuper: true) { emoji in
                        showReactions = false
                        if let emoji, SuperReaction.isSuper(emoji) {
                            Task {
                                try? await Task.sleep(for: .milliseconds(350))
                                playBurst(emoji)
                            }
                        }
                        setReaction(emoji)
                    }
                }
                if !post.reactions.isEmpty {
                    HStack(spacing: 1) {
                        ForEach(topReactions, id: \.self) { ReactionGlyph(value: $0, size: 10) }
                        Text(" \(post.reactions.count)")
                    }
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .overlayShadow()
                }
            }

            VStack(spacing: 2) {
                OverlayButton(symbol: post.commentCount > 0 ? "ellipsis.message.fill" : "message.fill") {
                    showComments = true
                }
                if post.commentCount > 0 {
                    Text("\(post.commentCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .overlayShadow()
                }
            }

            OverlayButton(symbol: "paperplane.fill") {
                showSend = true
            }
        }
    }

    /// 多いリアクション上位2つ (スーパーリアクションはベクターで表示)
    private var topReactions: [String] {
        let counts = Dictionary(grouping: post.reactions.values, by: { $0 }).mapValues(\.count)
        return counts.sorted { $0.value > $1.value }.prefix(2).map(\.key)
    }

    /// 直前にしたリアクションをすぐ付ける (ダブルタップ / ボタン長押し)
    private func quickReact() {
        var emoji = lastReaction
        // 解放していないスーパーリアクションは使えない
        if let kind = SuperReaction.from(emoji), !(session.me?.owns(kind.product) ?? false) { emoji = "❤️" }
        Haptics.success()
        playBurst(emoji)
        if myReaction != emoji { setReaction(emoji) }
    }

    private func playBurst(_ emoji: String) {
        burstToken += 1
        withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { burst = emoji }
        let token = burstToken
        let hold = SuperReaction.isSuper(emoji) ? 1100 : 650
        Task {
            try? await Task.sleep(for: .milliseconds(hold))
            guard token == burstToken else { return }
            withAnimation(.easeOut(duration: 0.3)) { burst = nil }
        }
    }

    private func setReaction(_ emoji: String?) {
        guard let uid = session.uid, let id = post.id else { return }
        if let emoji {
            var list = recentRaw.split(separator: " ").map(String.init).filter { $0 != emoji }
            list.insert(emoji, at: 0)
            recentRaw = list.prefix(12).joined(separator: " ")
        }
        withAnimation(.bouncy) {
            if let emoji { post.reactions[uid] = emoji } else { post.reactions.removeValue(forKey: uid) }
        }
        Task { await PostService.react(postId: id, authorId: post.authorId, uid: uid, emoji: emoji) }
    }
}

/// 写真ライブラリへの保存
enum PhotoSaver {
    static func save(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw AppError.notSignedIn }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }
}

/// 写真上の丸いガラスボタン
struct OverlayButton: View {
    var symbol: String?
    var emoji: String?
    let action: () -> Void
    /// 長押しした時の動作 (指定するとタップと長押しを使い分ける)
    var longPressAction: (() -> Void)? = nil

    var body: some View {
        if let longPressAction {
            label
                .contentShape(Circle())
                .glassEffect(.regular.interactive(), in: .circle)
                .onTapGesture(perform: action)
                .onLongPressGesture(minimumDuration: 0.4, perform: longPressAction)
                .accessibilityAddTraits(.isButton)
        } else {
            Button(action: action) {
                label
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
        }
    }

    private var label: some View {
        Group {
            if let emoji {
                ReactionGlyph(value: emoji, size: 22)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 46, height: 46)
        .contentTransition(.symbolEffect(.replace))
    }
}
/// リアクションを選ぶシート。よく使う絵文字から選ぶか、絵文字キーボードで自由に入力できる
struct ReactionSheet: View {
    let reactions: [String: String]
    let current: String?
    /// 投稿ではスーパーリアクションも選べる
    var allowSuper = false
    let onSelect: (String?) -> Void

    @Environment(UserCache.self) private var users
    @Environment(SessionStore.self) private var session
    @State private var buying: SuperReaction?
    @State private var buyMessage: String?
    @State private var custom = ""
    @State private var typing = false
    @AppStorage("recentReactions") private var recentRaw = ""

    private var recent: [String] {
        recentRaw.split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    private var choices: [String] {
        var seen = Set<String>()
        return (recent + PostService.reactionEmojis).filter { !SuperReaction.isSuper($0) && seen.insert($0).inserted }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if allowSuper {
                        superSection
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 6)], spacing: 6) {
                        ForEach(choices, id: \.self) { emoji in
                            Button {
                                choose(emoji)
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 32))
                                    .frame(width: 52, height: 52)
                                    .background(current == emoji ? Color.secondary.opacity(0.25) : Color.clear, in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "face.smiling")
                            .foregroundStyle(.secondary)
                        EmojiTextField(text: $custom, isFirstResponder: $typing, placeholder: "ほかの絵文字を入力")
                            .frame(height: 24)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground), in: Capsule())
                    .onTapGesture { typing = true }
                    .onChange(of: custom) { _, new in
                        if let emoji = new.last(where: { $0.isEmojiLike }) {
                            custom = ""
                            choose(String(emoji))
                        } else if !new.isEmpty {
                            custom = ""
                        }
                    }

                    if current != nil {
                        Button(role: .destructive) {
                            Haptics.tap()
                            onSelect(nil)
                        } label: {
                            Label("リアクションを取り消す", systemImage: "arrow.uturn.backward")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    if !reactions.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("リアクション (\(reactions.count))")
                                .font(.headline)
                            ForEach(reactions.sorted { $0.key < $1.key }, id: \.key) { pair in
                                let uid = pair.key
                                let emoji = pair.value
                                HStack(spacing: 12) {
                                    UserAvatar(id: uid, size: 34)
                                    VStack(alignment: .leading, spacing: 0) {
                                        UserName(id: uid).font(.subheadline.weight(.semibold))
                                        UserName(id: uid, handle: true).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    ReactionGlyph(value: emoji, size: 26)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("リアクション")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .task { await users.load(Array(reactions.keys)) }
        .alert(
            buying.map { "「\($0.name)」を \($0.price) コインで解放しますか？" } ?? "",
            isPresented: Binding(get: { buying != nil }, set: { if !$0 { buying = nil } })
        ) {
            Button("解放") { buy() }
            Button("キャンセル", role: .cancel) { buying = nil }
        } message: {
            Text("一度解放すると何度でも使えます。所持コイン: \(session.me?.coins ?? 0) 枚")
        }
        .alert(buyMessage ?? "", isPresented: Binding(get: { buyMessage != nil }, set: { if !$0 { buyMessage = nil } })) {
            Button("OK") {}
        }
    }

    private var superSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("スーパーリアクション", systemImage: "sparkles")
                .font(.subheadline.weight(.bold))
            HStack(spacing: 0) {
                ForEach(SuperReaction.allCases) { kind in
                    let owned = session.me?.owns(kind.product) ?? false
                    Button {
                        if owned { choose(kind.value) } else { buying = kind }
                    } label: {
                        VStack(spacing: 4) {
                            SuperReactionIcon(kind: kind)
                                .frame(width: 40, height: 40)
                                .saturation(owned ? 1 : 0.3)
                                .opacity(owned ? 1 : 0.6)
                                .overlay(alignment: .bottomTrailing) {
                                    if !owned {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(3)
                                            .background(.black.opacity(0.6), in: Circle())
                                    }
                                }
                                .padding(6)
                                .background(current == kind.value ? Color.secondary.opacity(0.25) : Color.clear, in: Circle())
                            Text(owned ? kind.name : "\(kind.price)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func buy() {
        guard let kind = buying, let me = session.me else { return }
        buying = nil
        guard (me.coins ?? 0) >= kind.price else {
            buyMessage = "コインが足りません (あと \(kind.price - (me.coins ?? 0)) 枚)"
            return
        }
        Task {
            do {
                try await ShopService.buy(kind.product, me: me)
                Haptics.success()
                choose(kind.value)
            } catch {
                buyMessage = error.localizedDescription
            }
        }
    }

    private func choose(_ emoji: String) {
        Haptics.tap()
        var list = recent.filter { $0 != emoji }
        list.insert(emoji, at: 0)
        recentRaw = list.prefix(12).joined(separator: " ")
        onSelect(emoji)
    }
}

extension Character {
    /// 絵文字かどうか (数字や記号の単体は除く)
    var isEmojiLike: Bool {
        guard let first = unicodeScalars.first else { return false }
        if first.properties.isEmojiPresentation { return true }
        return first.properties.isEmoji && (unicodeScalars.count > 1 || first.value > 0x238C)
    }
}

/// 絵文字キーボードで開くテキストフィールド
struct EmojiTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFirstResponder: Bool
    var placeholder: String

    final class EmojiField: UITextField {
        override var textInputMode: UITextInputMode? {
            UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: EmojiTextField
        init(_ parent: EmojiTextField) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.isFirstResponder = false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> EmojiField {
        let field = EmojiField()
        field.placeholder = placeholder
        field.delegate = context.coordinator
        field.font = .preferredFont(forTextStyle: .body)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: EmojiField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        if isFirstResponder && !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
    }
}
private struct Hideable: ViewModifier {
    let hidden: Bool
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(hidden ? 0.82 : 1, anchor: anchor)
            .opacity(hidden ? 0 : 1)
            .allowsHitTesting(!hidden)
    }
}

extension View {
    func hideable(_ hidden: Bool, anchor: UnitPoint) -> some View {
        modifier(Hideable(hidden: hidden, anchor: anchor))
    }
}
