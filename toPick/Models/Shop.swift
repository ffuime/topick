import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import FirebaseFirestore

/// コインで買える商品
struct ShopProduct: Identifiable, Hashable {
    let id: String
    let name: String
    let price: Int
}

// MARK: - #タグのデザイン

enum TagStyle: String, CaseIterable, Identifiable {
    case classic, ink, brand, mint, sakura, ocean, sunset, typewriter, chalk, ghost, neon, retro, gold, sticker, pop, holo

    var id: String { rawValue }

    var product: ShopProduct { ShopProduct(id: "tag.\(rawValue)", name: name, price: price) }

    var name: String {
        switch self {
        case .classic: "クラシック"
        case .ink: "インク"
        case .brand: "パープル"
        case .mint: "ミント"
        case .sakura: "さくら"
        case .ocean: "オーシャン"
        case .sunset: "サンセット"
        case .typewriter: "タイプライター"
        case .chalk: "黒板"
        case .ghost: "ゴースト"
        case .neon: "ネオン"
        case .retro: "レトロ"
        case .gold: "ゴールド"
        case .sticker: "ステッカー"
        case .pop: "ポップ"
        case .holo: "ホログラム"
        }
    }

    var price: Int {
        switch self {
        case .classic: 0
        case .ink, .brand: 10
        case .mint, .sakura, .typewriter: 15
        case .sunset, .ocean, .chalk, .ghost: 20
        case .neon, .retro, .pop: 25
        case .sticker, .gold: 30
        case .holo: 40
        }
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    var background: AnyShapeStyle {
        switch self {
        case .classic, .typewriter: AnyShapeStyle(Color.white)
        case .ink: AnyShapeStyle(Color.black)
        case .brand: AnyShapeStyle(Color.brand)
        case .mint: AnyShapeStyle(Self.rgb(0.62, 0.95, 0.82))
        case .sakura: AnyShapeStyle(Self.rgb(1, 0.82, 0.88))
        case .ocean: AnyShapeStyle(LinearGradient(colors: [Self.rgb(0.1, 0.45, 0.95), Self.rgb(0.2, 0.85, 0.9)], startPoint: .leading, endPoint: .trailing))
        case .sunset: AnyShapeStyle(LinearGradient(colors: [Self.rgb(1, 0.55, 0.3), Self.rgb(0.95, 0.3, 0.55)], startPoint: .leading, endPoint: .trailing))
        case .chalk: AnyShapeStyle(Self.rgb(0.16, 0.3, 0.24))
        case .ghost: AnyShapeStyle(Color.black.opacity(0.25))
        case .neon: AnyShapeStyle(Self.rgb(0.06, 0.06, 0.1))
        case .retro: AnyShapeStyle(Self.rgb(0.98, 0.93, 0.8))
        case .gold: AnyShapeStyle(LinearGradient(colors: [Self.rgb(1, 0.88, 0.45), Self.rgb(0.8, 0.58, 0.15), Self.rgb(1, 0.92, 0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
        case .sticker: AnyShapeStyle(Self.rgb(1, 0.86, 0.2))
        case .pop: AnyShapeStyle(Self.rgb(1, 0.25, 0.3))
        case .holo: AnyShapeStyle(LinearGradient(colors: [Self.rgb(0.75, 0.85, 1), Self.rgb(1, 0.78, 0.95), Self.rgb(0.8, 1, 0.9), Self.rgb(1, 0.95, 0.75)], startPoint: .leading, endPoint: .trailing))
        }
    }

    var foreground: Color {
        switch self {
        case .classic, .mint, .sticker, .typewriter, .holo: .black
        case .ink, .brand, .sunset, .ocean, .ghost, .pop: .white
        case .sakura: Self.rgb(0.75, 0.2, 0.4)
        case .chalk: Self.rgb(0.95, 0.95, 0.9)
        case .neon: Self.rgb(0.35, 1, 0.6)
        case .retro: Self.rgb(0.55, 0.2, 0.15)
        case .gold: Self.rgb(0.35, 0.22, 0.02)
        }
    }

    var design: Font.Design {
        switch self {
        case .retro: .serif
        case .typewriter, .chalk: .monospaced
        case .sticker, .mint, .sakura, .pop: .rounded
        default: .default
        }
    }

    var cornerRatio: CGFloat {
        switch self {
        case .sticker, .pop, .ghost: 0.5
        case .mint, .sakura: 0.3
        case .holo, .ocean: 0.2
        default: 0
        }
    }

    /// 文字の光 (ネオンなど)
    var glow: Color? {
        switch self {
        case .neon: foreground
        case .holo: .white
        default: nil
        }
    }

    /// 縁取り
    var outline: Color? {
        switch self {
        case .sticker, .pop, .ghost: .white
        case .typewriter: .black
        case .gold: Self.rgb(1, 0.95, 0.7)
        default: nil
        }
    }

    static func from(_ raw: String?) -> TagStyle { raw.flatMap(TagStyle.init(rawValue:)) ?? .classic }
}

// MARK: - プロフィールの枠

enum AvatarFrame: String, CaseIterable, Identifiable {
    case brand, mono, sakura, mint, ice, ocean, sunset, candy, gold, fire, neon, galaxy, aurora, rainbow

    var id: String { rawValue }

    var product: ShopProduct { ShopProduct(id: "frame.\(rawValue)", name: name, price: price) }

    var name: String {
        switch self {
        case .brand: "パープル"
        case .mono: "モノクロ"
        case .sakura: "さくら"
        case .mint: "ミント"
        case .ice: "アイス"
        case .ocean: "オーシャン"
        case .sunset: "サンセット"
        case .candy: "キャンディ"
        case .gold: "ゴールド"
        case .fire: "ファイア"
        case .neon: "ネオン"
        case .galaxy: "ギャラクシー"
        case .aurora: "オーロラ"
        case .rainbow: "レインボー"
        }
    }

    var price: Int {
        switch self {
        case .brand, .mono, .sakura, .mint: 20
        case .ice, .ocean, .sunset, .candy: 30
        case .gold, .fire, .neon: 40
        case .galaxy, .aurora, .rainbow: 50
        }
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    private var colors: [Color] {
        switch self {
        case .brand: [Color.brand, Self.rgb(0.8, 0.6, 1), Color.brand]
        case .mono: [.white, .gray, .black, .gray, .white]
        case .sakura: [Self.rgb(1, 0.75, 0.85), .white, Self.rgb(1, 0.55, 0.7), Self.rgb(1, 0.75, 0.85)]
        case .mint: [Self.rgb(0.55, 0.95, 0.8), Self.rgb(0.85, 1, 0.95), Self.rgb(0.3, 0.8, 0.65), Self.rgb(0.55, 0.95, 0.8)]
        case .ice: [.cyan, .white, .blue, .cyan]
        case .ocean: [Self.rgb(0.05, 0.3, 0.8), Self.rgb(0.2, 0.85, 0.95), Self.rgb(0.05, 0.5, 0.9), Self.rgb(0.05, 0.3, 0.8)]
        case .sunset: [Self.rgb(1, 0.5, 0.25), Self.rgb(1, 0.3, 0.5), Self.rgb(0.6, 0.25, 0.75), Self.rgb(1, 0.5, 0.25)]
        case .candy: [Self.rgb(1, 0.5, 0.75), Self.rgb(0.55, 0.8, 1), Self.rgb(1, 0.95, 0.5), Self.rgb(1, 0.5, 0.75)]
        case .gold: [Self.rgb(1, 0.85, 0.4), Self.rgb(0.75, 0.5, 0.1), Self.rgb(1, 0.95, 0.6), Self.rgb(1, 0.85, 0.4)]
        case .fire: [.red, .orange, .yellow, .orange, .red]
        case .neon: [Self.rgb(0.2, 1, 0.6), Self.rgb(1, 0.2, 0.8), Self.rgb(0.2, 0.9, 1), Self.rgb(0.2, 1, 0.6)]
        case .galaxy: [Self.rgb(0.1, 0.05, 0.35), Self.rgb(0.5, 0.2, 0.9), Self.rgb(0.95, 0.6, 1), Self.rgb(0.1, 0.2, 0.6), Self.rgb(0.1, 0.05, 0.35)]
        case .aurora: [Self.rgb(0.2, 0.95, 0.6), Self.rgb(0.25, 0.6, 1), Self.rgb(0.7, 0.35, 1), Self.rgb(0.2, 0.95, 0.6)]
        case .rainbow: [.red, .orange, .yellow, .green, .blue, .purple, .red]
        }
    }

    var style: AnyShapeStyle { AnyShapeStyle(AngularGradient(colors: colors, center: .center)) }

    static func from(_ raw: String?) -> AvatarFrame? { raw.flatMap(AvatarFrame.init(rawValue:)) }
}

// MARK: - 撮影フィルター

enum PhotoFilter: String, CaseIterable, Identifiable {
    case none, vivid, mono, warm, cool, fade, chrome, instant, noir

    var id: String { rawValue }

    var product: ShopProduct { ShopProduct(id: "filter.\(rawValue)", name: name, price: price) }

    var name: String {
        switch self {
        case .none: "なし"
        case .vivid: "ビビッド"
        case .mono: "モノクロ"
        case .warm: "ウォーム"
        case .cool: "クール"
        case .fade: "フェード"
        case .chrome: "クローム"
        case .instant: "インスタント"
        case .noir: "ノワール"
        }
    }

    var price: Int {
        switch self {
        case .none, .vivid, .mono: 0
        case .warm, .cool: 10
        case .fade, .chrome: 15
        case .instant, .noir: 20
        }
    }

    private static let context = CIContext()

    func apply(_ image: UIImage) -> UIImage {
        guard self != .none, let input = CIImage(image: image) else { return image }
        let output: CIImage?
        switch self {
        case .none:
            output = input
        case .vivid:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.saturation = 1.35
            f.contrast = 1.08
            output = f.outputImage
        case .mono:
            let f = CIFilter.photoEffectMono(); f.inputImage = input; output = f.outputImage
        case .warm, .cool:
            let f = CIFilter.colorMatrix()
            f.inputImage = input
            let warm = self == .warm
            f.rVector = CIVector(x: warm ? 1.08 : 0.92, y: 0, z: 0, w: 0)
            f.gVector = CIVector(x: 0, y: 1, z: 0, w: 0)
            f.bVector = CIVector(x: 0, y: 0, z: warm ? 0.88 : 1.1, w: 0)
            f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            output = f.outputImage
        case .fade:
            let f = CIFilter.photoEffectFade(); f.inputImage = input; output = f.outputImage
        case .chrome:
            let f = CIFilter.photoEffectChrome(); f.inputImage = input; output = f.outputImage
        case .instant:
            let f = CIFilter.photoEffectInstant(); f.inputImage = input; output = f.outputImage
        case .noir:
            let f = CIFilter.photoEffectNoir(); f.inputImage = input; output = f.outputImage
        }
        guard let output, let cg = Self.context.createCGImage(output, from: input.extent) else { return image }
        return UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
    }
}

// MARK: - 所持品

extension AppUser {
    func owns(_ product: ShopProduct) -> Bool {
        product.price == 0 || (owned ?? []).contains(product.id)
    }

    var freezes: Int { streakFreezes ?? 0 }

    /// 途切れていない連続日数 (ストリーク保護で埋められる日も考える)
    var currentStreak: Int {
        guard let last = lastPostDate else { return 0 }
        if last == DayClock.topicDate() || last == DayClock.date(byAdding: -1) { return streak }
        if last == DayClock.date(byAdding: -2), freezes >= 1 { return streak }
        if last == DayClock.date(byAdding: -3), freezes >= 2 { return streak }
        return 0
    }
}

enum ShopService {
    static let streakFreezePrice = 15
    static let maxFreezes = 2

    static func buy(_ product: ShopProduct, me: AppUser) async throws {
        guard (me.coins ?? 0) >= product.price else { throw AppError.notEnoughCoins }
        let batch = FS.db.batch()
        batch.updateData([
            "coins": FieldValue.increment(Int64(-product.price)),
            "owned": FieldValue.arrayUnion([product.id]),
        ], forDocument: FS.users.document(me.uid))
        addHistory(batch, uid: me.uid, amount: -product.price, reason: "「\(product.name)」を購入")
        try await batch.commit()
    }

    static func buyStreakFreeze(me: AppUser) async throws {
        guard (me.coins ?? 0) >= streakFreezePrice else { throw AppError.notEnoughCoins }
        guard me.freezes < maxFreezes else { return }
        let batch = FS.db.batch()
        batch.updateData([
            "coins": FieldValue.increment(Int64(-streakFreezePrice)),
            "streakFreezes": FieldValue.increment(Int64(1)),
        ], forDocument: FS.users.document(me.uid))
        addHistory(batch, uid: me.uid, amount: -streakFreezePrice, reason: "ストリーク保護を購入")
        try await batch.commit()
    }

    static func equipTag(_ style: TagStyle, uid: String) async throws {
        try await FS.users.document(uid).updateData(["tagStyle": style.rawValue])
    }

    static func equipFrame(_ frame: AvatarFrame?, uid: String) async throws {
        let value: Any
        if let frame { value = frame.rawValue } else { value = FieldValue.delete() }
        try await FS.users.document(uid).updateData(["frame": value])
    }

    static func addHistory(_ batch: WriteBatch, uid: String, amount: Int, reason: String, postId: String? = nil) {
        var data: [String: Any] = [
            "amount": amount,
            "reason": reason,
            "createdAt": Timestamp(date: .now),
        ]
        if let postId { data["postId"] = postId }
        batch.setData(data, forDocument: FS.users.document(uid).collection("coinHistory").document())
    }
}
