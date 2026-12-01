import SwiftUI
import FirebaseFirestore

/// マイページ上部の背景テーマ
enum ProfileTheme: String, CaseIterable, Identifiable {
    case lavender, mint, peach, sunset, ocean, berry, photo, aurora, starry

    var id: String { rawValue }
    var product: ShopProduct { ShopProduct(id: "backdrop.\(rawValue)", name: name, price: price) }

    var name: String {
        switch self {
        case .lavender: "ラベンダー"
        case .mint: "ミント"
        case .peach: "ピーチ"
        case .sunset: "サンセット"
        case .ocean: "オーシャン"
        case .berry: "ベリー"
        case .photo: "自分の写真"
        case .aurora: "オーロラ (アニメーション)"
        case .starry: "星空 (アニメーション)"
        }
    }

    var price: Int {
        switch self {
        case .lavender, .mint, .peach: 20
        case .sunset, .ocean, .berry: 30
        case .photo: 40
        case .aurora, .starry: 50
        }
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    var colors: [Color] {
        switch self {
        case .lavender: [Self.rgb(0.62, 0.52, 0.95), Self.rgb(0.38, 0.28, 0.75)]
        case .mint: [Self.rgb(0.3, 0.78, 0.65), Self.rgb(0.1, 0.45, 0.45)]
        case .peach: [Self.rgb(1, 0.62, 0.5), Self.rgb(0.85, 0.35, 0.45)]
        case .sunset: [Self.rgb(1, 0.55, 0.25), Self.rgb(0.9, 0.25, 0.5), Self.rgb(0.4, 0.15, 0.6)]
        case .ocean: [Self.rgb(0.1, 0.65, 0.9), Self.rgb(0.05, 0.3, 0.7), Self.rgb(0.02, 0.12, 0.35)]
        case .berry: [Self.rgb(0.85, 0.2, 0.55), Self.rgb(0.45, 0.1, 0.5), Self.rgb(0.15, 0.05, 0.3)]
        case .photo, .aurora, .starry: [Self.rgb(0.1, 0.1, 0.2), Self.rgb(0.05, 0.05, 0.1)]
        }
    }

    /// 暗い背景 (外観モードに関係なく白文字)
    var isDark: Bool { self == .photo || self == .aurora || self == .starry }

    static func from(_ raw: String?) -> ProfileTheme? { raw.flatMap(ProfileTheme.init(rawValue:)) }
}

/// 背景テーマの描画 (アイコンのぼかしの代わり)
struct ProfileThemeView: View {
    let theme: ProfileTheme
    let user: AppUser?
    @State private var photo: UIImage?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        switch theme {
        case .aurora:
            AuroraBackdrop()
        case .starry:
            StarryBackdrop()
        case .photo:
            ZStack {
                LinearGradient(colors: theme.colors, startPoint: .top, endPoint: .bottom)
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 6, opaque: true)
                        .overlay(Color.black.opacity(0.35))
                        .transition(.opacity)
                }
            }
            .task(id: user?.backdropVersion) {
                guard let uid = user?.id else { return }
                let img = await ProfileThemeService.photo(uid: uid, version: user?.backdropVersion ?? 0)
                withAnimation(.smooth) { photo = img }
            }
        default:
            // ライトモードは白を重ねて明るく (文字は黒)
            LinearGradient(colors: theme.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(scheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.5))
        }
    }
}

/// ゆっくり揺らめくオーロラ
struct AuroraBackdrop: View {
    var body: some View {
        SwiftUI.TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                ZStack {
                    LinearGradient(colors: [Color(red: 0.02, green: 0.04, blue: 0.12), Color(red: 0.05, green: 0.02, blue: 0.15)], startPoint: .top, endPoint: .bottom)
                    ForEach(0..<4, id: \.self) { i in
                        let d = Double(i)
                        Ellipse()
                            .fill([Color(red: 0.2, green: 1, blue: 0.6), Color(red: 0.2, green: 0.6, blue: 1), Color(red: 0.7, green: 0.3, blue: 1), Color(red: 0.3, green: 0.95, blue: 0.85)][i])
                            .frame(width: w * 0.9, height: h * 0.22)
                            .rotationEffect(.degrees(-18 + sin(t * 0.3 + d) * 14))
                            .offset(x: sin(t * 0.21 + d * 1.7) * w * 0.25, y: h * (0.12 + 0.1 * d) + cos(t * 0.27 + d) * h * 0.05)
                            .opacity(0.55)
                    }
                }
                .blur(radius: 34)
                .frame(width: w, height: h)
            }
        }
    }
}

/// またたく星空
struct StarryBackdrop: View {
    private struct Star { let x, y, r, phase: Double }
    private static let stars: [Star] = {
        var g = SystemRandomNumberGenerator()
        return (0..<90).map { _ in
            Star(x: .random(in: 0...1, using: &g), y: .random(in: 0...1, using: &g),
                 r: .random(in: 0.6...1.8, using: &g), phase: .random(in: 0...(2 * .pi), using: &g))
        }
    }()

    var body: some View {
        SwiftUI.TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { c, size in
                c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(red: 0.03, green: 0.03, blue: 0.12), Color(red: 0.15, green: 0.08, blue: 0.3)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                for s in Self.stars {
                    let a = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 1.6 + s.phase))
                    let rect = CGRect(x: s.x * size.width, y: s.y * size.height, width: s.r * 2, height: s.r * 2)
                    c.fill(Path(ellipseIn: rect), with: .color(.white.opacity(a)))
                }
            }
        }
    }
}

enum ProfileThemeService {
    static func equip(_ theme: ProfileTheme?, uid: String) async throws {
        let value: Any
        if let theme { value = theme.rawValue } else { value = FieldValue.delete() }
        try await FS.users.document(uid).updateData(["backdrop": value])
    }

    /// 自分の投稿写真を背景にする (画像はユーザー本体とは別の文書に置き、背景を出す時だけ読む)
    static func setPhoto(_ image: UIImage, uid: String) async throws {
        let small = ImageCodec.resize(image, maxSide: 900)
        guard let data = small.jpegData(compressionQuality: 0.6) else { throw AppError.notSignedIn }
        try await FS.users.document(uid).collection("backdrop").document("image").setData(["image": data])
        try await FS.users.document(uid).updateData([
            "backdrop": ProfileTheme.photo.rawValue,
            "backdropVersion": FieldValue.increment(Int64(1)),
        ])
    }

    static func photo(uid: String, version: Int) async -> UIImage? {
        let key = "backdrop-\(uid)-\(version)"
        if let hit = ImageCache.shared.image(for: key, data: nil) { return hit }
        guard let snap = try? await FS.users.document(uid).collection("backdrop").document("image").getDocument(),
              let data = snap.data()?["image"] as? Data else { return nil }
        return ImageCache.shared.image(for: key, data: data)
    }
}

/// 背景にする自分の写真を選ぶ
struct BackdropPhotoPicker: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var posts: [Post] = []
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            if loading {
                ProgressView().padding(.top, 60)
            } else if posts.isEmpty {
                ContentUnavailableView("まだ投稿がありません", systemImage: "photo", description: Text("写真を投稿すると、背景に使えます"))
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(posts) { post in
                        Button {
                            choose(post)
                        } label: {
                            PhotoFrame(image: ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.displayData))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .overlay { if saving { ProgressView().controlSize(.large) } }
        .disabled(saving)
        .navigationTitle("背景にする写真")
        .navigationBarTitleDisplayMode(.inline)
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        }
        .task {
            guard let uid = session.uid else { return }
            posts = (try? await PostService.userPosts(uid, viewer: uid, isFriend: true, after: nil, limit: 60))?.0 ?? []
            loading = false
        }
    }

    private func choose(_ post: Post) {
        guard let uid = session.uid else { return }
        saving = true
        Task {
            let image = await PostService.fullImage(of: post)
                ?? ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.displayData)
            do {
                guard let image else { throw AppError.notSignedIn }
                try await ProfileThemeService.setPhoto(image, uid: uid)
                Haptics.success()
                dismiss()
            } catch {
                self.error = "背景を設定できませんでした"
            }
            saving = false
        }
    }
}
