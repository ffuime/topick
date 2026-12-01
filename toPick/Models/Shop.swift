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
    case classic, ink, brand, mint, sunset, neon, retro, sticker

    var id: String { rawValue }

    var product: ShopProduct { ShopProduct(id: "tag.\(rawValue)", name: name, price: price) }

    var name: String {
        switch self {
        case .classic: "クラシック"
        case .ink: "インク"
        case .brand: "パープル"
        case .mint: "ミント"
        case .sunset: "サンセット"
        case .neon: "ネオン"
        case .retro: "レトロ"
        case .sticker: "ステッカー"
        }
    }

    var price: Int {
        switch self {
        case .classic: 0
        case .ink, .brand: 10
        case .mint: 15
        case .sunset: 20
        case .neon, .retro: 25
        case .sticker: 30
        }
    }

    var background: AnyShapeStyle {
        switch self {
        case .classic: AnyShapeStyle(Color.white)
        case .ink: AnyShapeStyle(Color.black)
        case .brand: AnyShapeStyle(Color.brand)
        case .mint: AnyShapeStyle(Color(red: 0.62, green: 0.95, blue: 0.82))
        case .sunset: AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.55, blue: 0.3), Color(red: 0.95, green: 0.3, blue: 0.55)], startPoint: .leading, endPoint: .trailing))
        case .neon: AnyShapeStyle(Color(red: 0.06, green: 0.06, blue: 0.1))
        case .retro: AnyShapeStyle(Color(red: 0.98, green: 0.93, blue: 0.8))
        case .sticker: AnyShapeStyle(Color(red: 1, green: 0.86, blue: 0.2))
        }
    }

    var foreground: Color {
        switch self {
        case .classic, .mint, .sticker: .black
        case .ink, .brand, .sunset: .white
        case .neon: Color(red: 0.35, green: 1, blue: 0.6)
        case .retro: Color(red: 0.55, green: 0.2, blue: 0.15)
        }
    }

    var design: Font.Design {
        switch self {
        case .retro: .serif
        case .sticker, .mint: .rounded
        default: .default
        }
    }

    var cornerRatio: CGFloat {
        switch self {
        case .sticker: 0.5
        case .mint: 0.3
        default: 0
        }
    }

    static func from(_ raw: String?) -> TagStyle { raw.flatMap(TagStyle.init(rawValue:)) ?? .classic }
}

// MARK: - プロフィールの枠

enum AvatarFrame: String, CaseIterable, Identifiable {
    case brand, mono, ice, gold, fire, rainbow

    var id: String { rawValue }

    var product: ShopProduct { ShopProduct(id: "frame.\(rawValue)", name: name, price: price) }

    var name: String {
        switch self {
        case .brand: "パープル"
        case .mono: "モノクロ"
        case .ice: "アイス"
        case .gold: "ゴールド"
        case .fire: "ファイア"
        case .rainbow: "レインボー"
        }
    }

    var price: Int {
        switch self {
        case .brand, .mono: 20
        case .ice: 30
        case .gold, .fire: 40
        case .rainbow: 50
        }
    }

    var style: AnyShapeStyle {
        switch self {
        case .brand: AnyShapeStyle(AngularGradient(colors: [Color.brand, Color(red: 0.8, green: 0.6, blue: 1), Color.brand], center: .center))
        case .mono: AnyShapeStyle(AngularGradient(colors: [.white, .gray, .black, .gray, .white], center: .center))
        case .ice: AnyShapeStyle(AngularGradient(colors: [.cyan, .white, .blue, .cyan], center: .center))
        case .gold: AnyShapeStyle(AngularGradient(colors: [Color(red: 1, green: 0.85, blue: 0.4), Color(red: 0.75, green: 0.5, blue: 0.1), Color(red: 1, green: 0.95, blue: 0.6), Color(red: 1, green: 0.85, blue: 0.4)], center: .center))
        case .fire: AnyShapeStyle(AngularGradient(colors: [.red, .orange, .yellow, .orange, .red], center: .center))
        case .rainbow: AnyShapeStyle(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center))
        }
    }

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
