import Foundation
import UIKit
import FirebaseFirestore

enum FS {
    static var db: Firestore { FirebaseContext.db }
    static var users: CollectionReference { db.collection("users") }
    static var posts: CollectionReference { db.collection("posts") }
    static var conversations: CollectionReference { db.collection("conversations") }
}

enum DayClock {
    /// トピックの1日は JST 5:00 で切り替わる
    static func topicDate(_ now: Date = .now) -> String {
        date(byAdding: 0, to: now)
    }

    static func date(byAdding days: Int, to now: Date = .now) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let shifted = now.addingTimeInterval(-5 * 3600)
        let target = cal.date(byAdding: .day, value: days, to: shifted) ?? shifted
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: target)
    }

    private static var tokyoISO: Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return cal
    }

    /// 週間チャレンジのID (ISO週・月曜5:00切り替え) 例: w-2026-49
    static func weekId(_ now: Date = .now) -> String {
        let shifted = now.addingTimeInterval(-5 * 3600)
        let c = tokyoISO.dateComponents([.yearForWeekOfYear, .weekOfYear], from: shifted)
        return String(format: "w-%04d-%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }

    /// 月間チャレンジのID 例: m-2026-12
    static func monthId(_ now: Date = .now) -> String {
        "m-" + String(topicDate(now).prefix(7))
    }

    static func relative(_ date: Date) -> String {
        let s = Date.now.timeIntervalSince(date)
        if s < 60 { return "たった今" }
        if s < 3600 { return "\(Int(s / 60))分前" }
        if s < 86400 { return "\(Int(s / 3600))時間前" }
        if s < 86400 * 7 { return "\(Int(s / 86400))日前" }
        return date.formatted(.dateTime.month().day())
    }
}

enum ImageCodec {
    /// 3:4 にクロップ済みの画像を、Firestore ドキュメント(1MiB)に収まるよう JPEG 化する
    static func postJPEG(_ image: UIImage) throws -> Data {
        try jpeg(image, maxSide: 1440, maxBytes: 650_000)
    }

    /// タイムラインなど一覧表示用 (転送量を抑える)
    static func preview(_ image: UIImage) throws -> Data {
        try jpeg(image, maxSide: 1080, maxBytes: 150_000)
    }

    static func thumbnail(_ image: UIImage) throws -> Data {
        try jpeg(image, maxSide: 360, maxBytes: 60_000)
    }

    static func avatar(_ image: UIImage) throws -> Data {
        try jpeg(squareCrop(image), maxSide: 512, maxBytes: 120_000)
    }

    static func jpeg(_ image: UIImage, maxSide: CGFloat, maxBytes: Int) throws -> Data {
        var side = maxSide
        while side >= 120 {
            let resized = resize(image, maxSide: side)
            var q: CGFloat = 0.82
            while q >= 0.35 {
                if let d = resized.jpegData(compressionQuality: q), d.count <= maxBytes { return d }
                q -= 0.08
            }
            side *= 0.8
        }
        throw AppError.imageTooLarge
    }

    static func resize(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func squareCrop(_ image: UIImage) -> UIImage {
        let side = min(image.size.width, image.size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(at: CGPoint(x: (side - image.size.width) / 2, y: (side - image.size.height) / 2))
        }
    }
}

/// デコード済み画像のキャッシュ
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, UIImage>()

    init() { cache.countLimit = 120 }

    func image(for key: String, data: Data?) -> UIImage? {
        if let hit = cache.object(forKey: key as NSString) { return hit }
        guard let data, let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: key as NSString)
        return img
    }

    func remove(_ key: String) { cache.removeObject(forKey: key as NSString) }
}

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
