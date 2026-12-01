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

    /// 目次: 各見出しの画面上の位置 (今いる項目を強調するため)
    @State private var headerY: [ShopSection: CGFloat] = [:]
    @State private var tocBottom: CGFloat = 0

    private var currentSection: ShopSection {
        // 目次のすぐ下より上に来た見出しのうち、最後のもの
        let passed = ShopSection.allCases.filter { (headerY[$0] ?? .infinity) <= tocBottom + 24 }
        return passed.last ?? .items
    }

    private func toc(_ proxy: ScrollViewProxy) -> some View {
        ScrollViewReader { chips in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(ShopSection.allCases) { sec in
                        let active = sec == currentSection
                        Button {
                            Haptics.tap()
                            withAnimation(.smooth) { proxy.scrollTo(sec, anchor: .top) }
                        } label: {
                            Label(sec.title, systemImage: sec.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(active ? Color.white : Color.primary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(active ? Color.brand : Color(.secondarySystemFill), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(sec)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .animation(.snappy, value: currentSection)
            }
            .scrollIndicators(.hidden)
            .background(.bar)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { tocBottom = $0 }
            .onChange(of: currentSection) { _, sec in
                withAnimation(.smooth) { chips.scrollTo(sec, anchor: .center) }
            }
        }
    }
    private var coins: Int { me?.coins ?? 0 }

    var body: some View {
        ScrollViewReader { proxy in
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
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headerY[.items] = $0 }
            }
            .id(ShopSection.items)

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
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headerY[.tags] = $0 }
            } footer: {
                Text("これから投稿する写真のタグに使われます。")
            }
            .id(ShopSection.tags)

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
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headerY[.frames] = $0 }
            }
            .id(ShopSection.frames)

            Section {
                ForEach(SuperReaction.allCases) { kind in
                    let owned = me?.owns(kind.product) ?? false
                    HStack(spacing: 14) {
                        SuperReactionIcon(kind: kind)
                            .frame(width: 40, height: 40)
                            .frame(width: 44)
                        Text(kind.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        if owned {
                            Text("解放済み")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            priceButton(price: kind.price, disabled: false) {
                                confirm(kind.product) {
                                    guard let me else { return }
                                    try await ShopService.buy(kind.product, me: me)
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("スーパーリアクション")
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headerY[.reactions] = $0 }
            } footer: {
                Text("投稿のリアクションで使えます。写真の上で大きく弾けます。")
            }
            .id(ShopSection.reactions)

            Section {
                let current = ProfileTheme.from(me?.backdrop)
                HStack(spacing: 14) {
                    themeSwatch(nil)
                    Text("アイコンのぼかし").font(.subheadline.weight(.semibold))
                    Spacer()
                    stateButton(owned: true, inUse: current == nil, price: 0) { equipTheme(nil) }
                }
                ForEach(ProfileTheme.allCases) { theme in
                    let owned = me?.owns(theme.product) ?? false
                    HStack(spacing: 14) {
                        themeSwatch(theme)
                        Text(theme.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        if theme == .photo && owned {
                            // 写真はいつでも選び直せる
                            NavigationLink {
                                BackdropPhotoPicker()
                            } label: {
                                Text(current == .photo ? "写真を変える" : "写真を選ぶ")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .fixedSize()
                        } else {
                            stateButton(owned: owned, inUse: current == theme, price: theme.price) {
                                if owned {
                                    equipTheme(theme)
                                } else {
                                    confirm(theme.product) {
                                        guard let me else { return }
                                        try await ShopService.buy(theme.product, me: me)
                                        if theme != .photo { try await ProfileThemeService.equip(theme, uid: me.uid) }
                                    }
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("マイページの背景")
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headerY[.backdrops] = $0 }
            } footer: {
                Text("あなたのページを開いた人にも、この背景で表示されます。「自分の写真」は投稿した写真から選べます。")
            }
            .id(ShopSection.backdrops)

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
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { headerY[.filters] = $0 }
            } footer: {
                Text("撮影後の画面で選べます。")
            }
            .id(ShopSection.filters)
        }
        .safeAreaInset(edge: .top, spacing: 0) { toc(proxy) }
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

    private func themeSwatch(_ theme: ProfileTheme?) -> some View {
        Group {
            if let theme, theme != .photo {
                ProfileThemeView(theme: theme, user: nil)
            } else if theme == .photo {
                ZStack {
                    Color(.systemGray4)
                    Image(systemName: "photo.fill").foregroundStyle(.white)
                }
            } else {
                AvatarView(user: me, size: 44).blur(radius: 6)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func equipTheme(_ theme: ProfileTheme?) {
        guard let uid = session.uid else { return }
        Haptics.tap()
        Task { try? await ProfileThemeService.equip(theme, uid: uid) }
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

/// ショップの目次
enum ShopSection: String, CaseIterable, Identifiable, Hashable {
    case items, tags, frames, reactions, backdrops, filters

    var id: String { rawValue }

    var title: String {
        switch self {
        case .items: "アイテム"
        case .tags: "タグ"
        case .frames: "枠"
        case .reactions: "リアクション"
        case .backdrops: "背景"
        case .filters: "フィルター"
        }
    }

    var symbol: String {
        switch self {
        case .items: "flame.fill"
        case .tags: "number"
        case .frames: "circle.dashed"
        case .reactions: "sparkles"
        case .backdrops: "photo.fill"
        case .filters: "camera.filters"
        }
    }
}
