import SwiftUI

/// コインショップ (タグ・枠・フィルター・ストリーク保護)
struct ShopView: View {
    /// コインのシートとして開いた時は、上に枚数と獲得履歴へのリンクを出す
    var embedded = false
    @Environment(SessionStore.self) private var session
    @State private var pending: ShopProduct?
    @State private var pendingAction: (() async throws -> Void)?
    @State private var message: String?
    @State private var working = false

    private var me: AppUser? { session.me }
    private var coins: Int { me?.coins ?? 0 }

    var body: some View {
        List {
            if embedded {
                Section {
                    VStack(spacing: 6) {
                        Image(systemName: "dollarsign.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .orange)
                            .font(.system(size: 52))
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(coins)")
                                .font(.system(size: 44, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text("枚")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        Text("トピックやチャレンジを撮ってコインを集めよう")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .animation(.snappy, value: coins)
                    NavigationLink {
                        CoinHistoryView()
                    } label: {
                        Label("獲得履歴", systemImage: "clock.arrow.circlepath")
                            .font(.body.weight(.semibold))
                    }
                }
            } else {
                Section {
                    HStack {
                        Text("所持コイン")
                        Spacer()
                        CoinLabel(count: coins, plain: true)
                    }
                }
            }

            Section {
                HStack(spacing: 14) {
                    Image(systemName: "flame.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ストリーク保護").font(.body.weight(.semibold))
                        Text("撮り忘れた日があっても連続記録が途切れません。所持 \(me?.freezes ?? 0) / \(ShopService.maxFreezes)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    priceButton(price: ShopService.streakFreezePrice, disabled: (me?.freezes ?? 0) >= ShopService.maxFreezes) {
                        confirm(ShopProduct(id: "item.freeze", name: "ストリーク保護", price: ShopService.streakFreezePrice)) {
                            guard let me else { return }
                            try await ShopService.buyStreakFreeze(me: me)
                        }
                    }
                }
            } header: {
                Text("アイテム")
            }

            Section {
                ForEach(TagStyle.allCases) { style in
                    let owned = me?.owns(style.product) ?? false
                    let inUse = TagStyle.from(me?.tagStyle) == style
                    HStack(spacing: 14) {
                        TopicTag(title: "トピック", fontSize: 15, style: style)
                            .frame(width: 110, alignment: .leading)
                        Text(style.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        stateButton(owned: owned, inUse: inUse, price: style.price) {
                            if owned {
                                equipTag(style)
                            } else {
                                confirm(style.product) {
                                    guard let me else { return }
                                    try await ShopService.buy(style.product, me: me)
                                    try await ShopService.equipTag(style, uid: me.uid)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("#タグのデザイン")
            } footer: {
                Text("これから投稿する写真のタグに使われます。")
            }

            Section {
                HStack(spacing: 14) {
                    AvatarView(user: framed(nil), size: 44)
                    Text("枠なし").font(.subheadline.weight(.semibold))
                    Spacer()
                    stateButton(owned: true, inUse: me?.frame == nil, price: 0) { equipFrame(nil) }
                }
                ForEach(AvatarFrame.allCases) { frame in
                    let owned = me?.owns(frame.product) ?? false
                    HStack(spacing: 14) {
                        AvatarView(user: framed(frame), size: 44)
                        Text(frame.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        stateButton(owned: owned, inUse: me?.frame == frame.rawValue, price: frame.price) {
                            if owned {
                                equipFrame(frame)
                            } else {
                                confirm(frame.product) {
                                    guard let me else { return }
                                    try await ShopService.buy(frame.product, me: me)
                                    try await ShopService.equipFrame(frame, uid: me.uid)
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("プロフィールの枠")
            }

            Section {
                ForEach(PhotoFilter.allCases.filter { $0 != .none }) { filter in
                    let owned = me?.owns(filter.product) ?? false
                    HStack(spacing: 14) {
                        Image(systemName: "camera.filters")
                            .foregroundStyle(Color.brand)
                            .frame(width: 44)
                        Text(filter.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        if owned {
                            Text(filter.price == 0 ? "無料" : "解放済み")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            priceButton(price: filter.price, disabled: false) {
                                confirm(filter.product) {
                                    guard let me else { return }
                                    try await ShopService.buy(filter.product, me: me)
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("撮影フィルター")
            } footer: {
                Text("撮影後の画面で選べます。")
            }
        }
        .navigationTitle(embedded ? "コイン" : "ショップ")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(working)
        .alert(
            pending.map { "「\($0.name)」を \($0.price) コインで購入しますか？" } ?? "",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
        ) {
            Button("購入") { runPending() }
            Button("キャンセル", role: .cancel) { pending = nil; pendingAction = nil }
        } message: {
            Text("所持コイン: \(coins) 枚")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        }
    }

    private func framed(_ frame: AvatarFrame?) -> AppUser? {
        guard var u = me else { return nil }
        u.frame = frame?.rawValue
        return u
    }

    private func priceButton(price: Int, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "dollarsign.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .orange)
                Text("\(price)").monospacedDigit()
            }
            .font(.subheadline.weight(.bold))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .disabled(disabled)
    }

    @ViewBuilder
    private func stateButton(owned: Bool, inUse: Bool, price: Int, action: @escaping () -> Void) -> some View {
        if inUse {
            Label("使用中", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.brand)
        } else if owned {
            Button("使う", action: action)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        } else {
            priceButton(price: price, disabled: false, action: action)
        }
    }

    private func confirm(_ product: ShopProduct, action: @escaping () async throws -> Void) {
        guard coins >= product.price else {
            message = "コインが足りません (あと \(product.price - coins) 枚)"
            return
        }
        pendingAction = action
        pending = product
    }

    private func runPending() {
        guard let action = pendingAction else { return }
        pending = nil
        pendingAction = nil
        working = true
        Task {
            do {
                try await action()
                Haptics.success()
            } catch {
                message = error.localizedDescription
            }
            working = false
        }
    }

    private func equipTag(_ style: TagStyle) {
        guard let uid = session.uid else { return }
        Haptics.tap()
        Task { try? await ShopService.equipTag(style, uid: uid) }
    }

    private func equipFrame(_ frame: AvatarFrame?) {
        guard let uid = session.uid else { return }
        Haptics.tap()
        Task { try? await ShopService.equipFrame(frame, uid: uid) }
    }
}
