import SwiftUI

/// アバター画像 (未設定ならイニシャル)
struct AvatarView: View {
    let user: AppUser?
    var size: CGFloat = 40

    var body: some View {
        let frame = AvatarFrame.from(user?.frame)
        core(size: frame == nil ? size : size * 0.8)
            .frame(width: size, height: size)
            .overlay {
                if let frame {
                    Circle().strokeBorder(frame.style, lineWidth: max(2, size * 0.06))
                }
            }
    }

    private func core(size: CGFloat) -> some View {
        ZStack {
            if let id = user?.id,
               let img = ImageCache.shared.image(for: "avatar-\(id)-\(user?.avatar?.count ?? 0)", data: user?.avatar) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle().fill(Color(.systemGray4))
                Text(String(user?.displayName.first ?? " "))
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// uid からユーザーを読み込んで表示するためのヘルパー
struct UserAvatar: View {
    @Environment(UserCache.self) private var users
    let id: String
    var size: CGFloat = 40

    var body: some View {
        AvatarView(user: users.users[id], size: size)
            .task(id: id) { await users.load(id) }
    }
}

struct UserName: View {
    @Environment(UserCache.self) private var users
    let id: String
    var handle = false

    var body: some View {
        let u = users.users[id]
        Text(handle ? "@\(u?.handle ?? "…")" : (u?.displayName ?? "…"))
            .task(id: id) { await users.load(id) }
    }
}

/// 難易度の星
struct DifficultyBadge: View {
    let difficulty: Int

    var body: some View {
        let level = Difficulty(rawValue: difficulty) ?? .normal
        if level == .extreme {
            // +α は星ではなくチップで表示
            Text("+α")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.brand, in: Capsule())
                .accessibilityLabel("+α")
        } else {
            stars(level)
        }
    }

    private func stars(_ level: Difficulty) -> some View {
        HStack(spacing: 1) {
            if level == .challenge {
                Image(systemName: "trophy.fill")
            } else {
                ForEach(0..<min(level.stars, 4), id: \.self) { _ in
                    Image(systemName: "star.fill")
                }
            }
        }
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(color(level))
    }

    private func color(_ level: Difficulty) -> Color {
        switch level {
        case .easy: .green
        case .normal: .orange
        case .hard: .red
        case .extreme: .purple
        case .challenge: .yellow
        }
    }
}

/// 投稿上に表示する「#トピック」タグ。右肩上がりに少し傾ける
struct TopicTag: View {
    let title: String
    var fontSize: CGFloat = 22
    var style: TagStyle = .classic

    var body: some View {
        Text("#\(title)")
            .font(.system(size: fontSize, weight: .heavy, design: style.design))
            .foregroundStyle(style.foreground)
            .shadow(color: style == .neon ? style.foreground.opacity(0.8) : .clear, radius: 6)
            .lineLimit(1)
            .padding(.horizontal, fontSize * 0.55)
            .padding(.vertical, fontSize * 0.28)
            .background(style.background, in: RoundedRectangle(cornerRadius: fontSize * style.cornerRatio, style: .continuous))
            .overlay {
                if style == .sticker {
                    RoundedRectangle(cornerRadius: fontSize * style.cornerRatio, style: .continuous)
                        .strokeBorder(.white, lineWidth: 2)
                }
            }
            .rotationEffect(.degrees(-3.5))
    }
}

/// 写真に重ねるキャプション。最大2行・収まらなければ縮小
struct CaptionText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .heavy))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.25)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
            .padding(.horizontal, 36)
    }
}

/// 3:4 の写真
struct PhotoFrame: View {
    let image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ProgressView()
                }
            }
            .clipped()
    }
}

/// 友だち選択グリッド (メッセージ送信・一緒にいた人)
struct FriendGrid: View {
    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @Binding var selection: Set<String>
    var multiple = true

    var body: some View {
        let friends = session.friends
        if friends.isEmpty {
            ContentUnavailableView("友だちがいません", systemImage: "person.2", description: Text("アカウントタブから友だちを追加しましょう"))
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12)], spacing: 16) {
                ForEach(friends, id: \.self) { id in
                    let selected = selection.contains(id)
                    Button {
                        Haptics.tap()
                        if selected {
                            selection.remove(id)
                        } else {
                            if !multiple { selection.removeAll() }
                            selection.insert(id)
                        }
                    } label: {
                        VStack(spacing: 6) {
                            UserAvatar(id: id, size: 58)
                                .padding(3)
                                .overlay {
                                    Circle().strokeBorder(selected ? Color.brand : .clear, lineWidth: 2.5)
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title3)
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, Color.brand)
                                    }
                                }
                            UserName(id: id)
                                .font(.caption)
                                .lineLimit(1)
                                .foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .task { await users.load(friends) }
        }
    }
}

/// 入力欄 + 送信ボタン。ボタンは入力欄の1行分と同じ高さ
struct ComposerBar: View {
    @Binding var text: String
    var placeholder: String
    var symbol = "arrow.up"
    var sending = false
    var allowEmpty = false
    var focus: FocusState<Bool>.Binding?
    let onSend: () -> Void

    private var height: CGFloat { 44 }

    private var canSend: Bool {
        !sending && (allowEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            field
                .lineLimit(1...5)
                .font(.body)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .frame(minHeight: height)
                .glassEffect(.regular, in: .rect(cornerRadius: height / 2))

            Button(action: onSend) {
                ZStack {
                    if sending {
                        ProgressView().tint(Color(.systemBackground))
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 17, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: height, height: height)
                .background(Color.brand.opacity(canSend ? 1 : 0.35), in: Circle())
                .animation(.snappy, value: canSend)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("送信")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var field: some View {
        if let focus {
            TextField(placeholder, text: $text, axis: .vertical)
                .focused(focus)
        } else {
            TextField(placeholder, text: $text, axis: .vertical)
        }
    }
}

/// ブランドカラーで塗りつぶしたメインボタン
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                Color.brand.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35),
                in: Capsule()
            )
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primaryFill: PrimaryButtonStyle { PrimaryButtonStyle() }
    static var brandFill: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension Color {
    /// ブランドカラー (紫・ライト/ダークで明るさが変わる)
    static let brand = Color("Brand")
}

extension View {
    /// 写真の上に置く要素の共通シャドウ
    func overlayShadow() -> some View {
        shadow(color: .black.opacity(0.35), radius: 4, y: 1)
    }
}
