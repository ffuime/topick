import SwiftUI
import UIKit
import ImageIO
import FirebaseFirestore

/// 1回ごとにコインを払って送る、動く絵文字のリアクション
/// 絵柄は Microsoft の Fluent Emoji (Animated, MIT License) を使う
enum SuperReaction: String, CaseIterable, Identifiable {
    case heart, fire, laugh, wow, clap, star

    var id: String { rawValue }
    /// post.reactions に保存する値
    var value: String { "super:\(rawValue)" }
    /// 1回あたりのコイン
    static let price = 5

    var name: String {
        switch self {
        case .heart: "ハート"
        case .fire: "ファイア"
        case .laugh: "大笑い"
        case .wow: "びっくり"
        case .clap: "拍手"
        case .star: "スター"
        }
    }

    /// アセットカタログのデータ名 (アニメーション PNG)
    var assetName: String { "super_\(rawValue)" }

    /// 弾けた時の粒の色
    var colors: [Color] {
        switch self {
        case .heart: [Color(red: 1, green: 0.3, blue: 0.4), Color(red: 1, green: 0.7, blue: 0.8), .white]
        case .fire: [.orange, .yellow, Color(red: 1, green: 0.3, blue: 0.2)]
        case .laugh, .wow: [.yellow, .orange, Color(red: 0.4, green: 0.75, blue: 1)]
        case .clap: [.yellow, Color(red: 1, green: 0.6, blue: 0.2), .white]
        case .star: [Color(red: 1, green: 0.85, blue: 0.3), .yellow, .white]
        }
    }

    static func from(_ value: String?) -> SuperReaction? {
        guard let value, value.hasPrefix("super:") else { return nil }
        let raw = String(value.dropFirst(6))
        if raw == "sparkle" { return .star }   // 以前の「キラキラ」
        return SuperReaction(rawValue: raw)
    }

    static func isSuper(_ value: String) -> Bool { value.hasPrefix("super:") }
}

extension ShopService {
    /// スーパーリアクションを1回送る分のコインを払う
    static func payForSuperReaction(_ kind: SuperReaction, me: AppUser) async throws {
        guard (me.coins ?? 0) >= SuperReaction.price else { throw AppError.notEnoughCoins }
        let batch = FS.db.batch()
        batch.updateData(["coins": FieldValue.increment(Int64(-SuperReaction.price))], forDocument: FS.users.document(me.uid))
        addHistory(batch, uid: me.uid, amount: -SuperReaction.price, reason: "スーパーリアクション「\(kind.name)」")
        try await batch.commit()
    }
}

/// アニメーション PNG を読み込んでコマに分ける (大きさごとにキャッシュ)
@MainActor
enum AnimatedEmoji {
    struct Frames {
        let images: [UIImage]
        let duration: Double
    }

    private static var cache: [String: Frames] = [:]

    static func frames(_ kind: SuperReaction, maxPixel: Int) -> Frames? {
        let key = "\(kind.rawValue)-\(maxPixel)"
        if let hit = cache[key] { return hit }
        guard let data = NSDataAsset(name: kind.assetName)?.data,
              let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(src)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        var images: [UIImage] = []
        var total = 0.0
        for i in 0..<count {
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, i, options as CFDictionary) else { continue }
            images.append(UIImage(cgImage: cg))
            let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any]
            let png = props?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
            let delay = (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double)
                ?? (png?[kCGImagePropertyAPNGDelayTime] as? Double) ?? 0.042
            total += delay > 0.01 ? delay : 0.042
        }
        guard !images.isEmpty else { return nil }
        let frames = Frames(images: images, duration: total)
        // 大きいコマ (弾ける演出用) は1種類だけ持つ
        if maxPixel > 200 { cache = cache.filter { !$0.key.hasSuffix("-\(maxPixel)") } }
        cache[key] = frames
        return frames
    }
}

/// スーパーリアクションの絵柄 (動く絵文字)
struct SuperReactionIcon: UIViewRepresentable {
    let kind: SuperReaction
    var animated = true
    /// 弾ける演出など、大きく表示する時
    var large = false

    func makeUIView(context: Context) -> UIImageView {
        let v = UIImageView()
        v.contentMode = .scaleAspectFit
        v.setContentHuggingPriority(.defaultLow, for: .horizontal)
        v.setContentHuggingPriority(.defaultLow, for: .vertical)
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        configure(v)
        return v
    }

    func updateUIView(_ v: UIImageView, context: Context) {
        if v.accessibilityIdentifier != kind.rawValue { configure(v) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIImageView, context: Context) -> CGSize? {
        let w = proposal.width ?? 40
        let h = proposal.height ?? w
        let s = min(w, h)
        return CGSize(width: s, height: s)
    }

    private func configure(_ v: UIImageView) {
        v.accessibilityIdentifier = kind.rawValue
        v.stopAnimating()
        guard let frames = AnimatedEmoji.frames(kind, maxPixel: large ? 256 : 120) else { return }
        if animated {
            v.animationImages = frames.images
            v.animationDuration = frames.duration
            v.image = frames.images.first
            v.startAnimating()
        } else {
            v.animationImages = nil
            v.image = frames.images.first
        }
    }
}

/// 絵文字・スーパーリアクションのどちらも表示する
struct ReactionGlyph: View {
    let value: String
    var size: CGFloat = 22

    var body: some View {
        if let kind = SuperReaction.from(value) {
            // 小さい表示は止めた絵にする
            SuperReactionIcon(kind: kind, animated: size >= 18)
                .frame(width: size * 1.2, height: size * 1.2)
        } else {
            Text(value).font(.system(size: size))
        }
    }
}

/// スーパーリアクションが写真の上で大きく弾ける演出
struct SuperBurst: View {
    let kind: SuperReaction
    @State private var pop = false
    @State private var spread = false

    var body: some View {
        ZStack {
            // 衝撃の輪
            Circle()
                .stroke(kind.colors[0], lineWidth: spread ? 1 : 12)
                .frame(width: spread ? 300 : 60, height: spread ? 300 : 60)
                .opacity(spread ? 0 : 0.8)
            // 飛び散る粒
            ForEach(0..<16, id: \.self) { i in
                let angle = Double(i) / 16 * 2 * .pi + (i.isMultiple(of: 2) ? 0.1 : -0.1)
                let dist: CGFloat = i.isMultiple(of: 3) ? 150 : 120
                Circle()
                    .fill(kind.colors[i % kind.colors.count])
                    .frame(width: i.isMultiple(of: 3) ? 14 : 9)
                    .offset(x: spread ? cos(angle) * dist : 0, y: spread ? sin(angle) * dist : 0)
                    .scaleEffect(spread ? 0.5 : 1)
                    .opacity(spread ? 0 : 1)
            }
            SuperReactionIcon(kind: kind, large: true)
                .frame(width: 170, height: 170)
                .scaleEffect(pop ? 1 : 0.2)
                .rotationEffect(.degrees(pop ? 0 : -25))
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) { pop = true }
            withAnimation(.easeOut(duration: 0.8).delay(0.05)) { spread = true }
        }
    }
}
