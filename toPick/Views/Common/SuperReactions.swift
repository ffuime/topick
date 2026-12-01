import SwiftUI

/// コインで解放する、独自のベクターで描いたリアクション
enum SuperReaction: String, CaseIterable, Identifiable {
    case heart, fire, laugh, wow, clap, sparkle

    var id: String { rawValue }
    /// post.reactions に保存する値
    var value: String { "super:\(rawValue)" }
    var price: Int { 30 }
    var product: ShopProduct { ShopProduct(id: "super.\(rawValue)", name: name, price: price) }

    var name: String {
        switch self {
        case .heart: "ハート"
        case .fire: "ファイア"
        case .laugh: "大笑い"
        case .wow: "びっくり"
        case .clap: "拍手"
        case .sparkle: "キラキラ"
        }
    }

    /// 弾けた時の粒の色
    var colors: [Color] {
        switch self {
        case .heart: [Color(red: 1, green: 0.35, blue: 0.55), Color(red: 1, green: 0.7, blue: 0.8), .white]
        case .fire: [.orange, .yellow, Color(red: 1, green: 0.3, blue: 0.2)]
        case .laugh, .wow: [.yellow, .orange, Color(red: 0.4, green: 0.75, blue: 1)]
        case .clap: [.yellow, Color(red: 1, green: 0.6, blue: 0.2), .white]
        case .sparkle: [Color(red: 1, green: 0.85, blue: 0.3), Color(red: 1, green: 0.6, blue: 0.9), Color(red: 0.6, green: 0.8, blue: 1)]
        }
    }

    static func from(_ value: String?) -> SuperReaction? {
        guard let value, value.hasPrefix("super:") else { return nil }
        return SuperReaction(rawValue: String(value.dropFirst(6)))
    }

    static func isSuper(_ value: String) -> Bool { value.hasPrefix("super:") }
}

/// 絵文字・スーパーリアクションのどちらも表示する
struct ReactionGlyph: View {
    let value: String
    var size: CGFloat = 22

    var body: some View {
        if let kind = SuperReaction.from(value) {
            SuperReactionIcon(kind: kind)
                .frame(width: size * 1.15, height: size * 1.15)
        } else {
            Text(value).font(.system(size: size))
        }
    }
}

/// スーパーリアクションの絵柄
struct SuperReactionIcon: View {
    let kind: SuperReaction

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                switch kind {
                case .heart:
                    Image(systemName: "heart.fill")
                        .resizable().scaledToFit()
                        .foregroundStyle(LinearGradient(colors: [Self.rgb(1, 0.5, 0.7), Self.rgb(0.92, 0.1, 0.35)], startPoint: .top, endPoint: .bottom))
                        .padding(s * 0.06)
                    Ellipse().fill(.white.opacity(0.6))
                        .frame(width: s * 0.2, height: s * 0.12)
                        .rotationEffect(.degrees(-35))
                        .offset(x: -s * 0.2, y: -s * 0.17)
                case .fire:
                    Image(systemName: "flame.fill")
                        .resizable().scaledToFit()
                        .foregroundStyle(LinearGradient(colors: [Self.rgb(1, 0.2, 0.15), .orange, .yellow], startPoint: .bottom, endPoint: .top))
                    Image(systemName: "flame.fill")
                        .resizable().scaledToFit()
                        .frame(width: s * 0.38)
                        .foregroundStyle(LinearGradient(colors: [.yellow, Self.rgb(1, 1, 0.85)], startPoint: .bottom, endPoint: .top))
                        .offset(y: s * 0.2)
                case .laugh:
                    Face(size: s) {
                        // 目: 「^ ^」
                        Path { p in
                            for x in [0.33, 0.67] {
                                p.move(to: CGPoint(x: s * (x - 0.1), y: s * 0.42))
                                p.addLine(to: CGPoint(x: s * x, y: s * 0.33))
                                p.addLine(to: CGPoint(x: s * (x + 0.1), y: s * 0.42))
                            }
                        }
                        .stroke(Self.rgb(0.35, 0.2, 0.05), style: StrokeStyle(lineWidth: s * 0.06, lineCap: .round, lineJoin: .round))
                        // 大きく開けた口
                        Path { p in
                            p.move(to: CGPoint(x: s * 0.26, y: s * 0.56))
                            p.addQuadCurve(to: CGPoint(x: s * 0.74, y: s * 0.56), control: CGPoint(x: s * 0.5, y: s * 0.98))
                            p.closeSubpath()
                        }
                        .fill(Self.rgb(0.45, 0.15, 0.1))
                        Ellipse().fill(Self.rgb(1, 0.45, 0.5))
                            .frame(width: s * 0.2, height: s * 0.1)
                            .offset(y: s * 0.22)
                        // 涙
                        ForEach([-1.0, 1.0], id: \.self) { side in
                            Image(systemName: "drop.fill")
                                .resizable().scaledToFit()
                                .frame(width: s * 0.13)
                                .foregroundStyle(Self.rgb(0.4, 0.75, 1))
                                .rotationEffect(.degrees(side * 40))
                                .offset(x: side * s * 0.43, y: -s * 0.02)
                        }
                    }
                case .wow:
                    Face(size: s) {
                        ForEach([-1.0, 1.0], id: \.self) { side in
                            Ellipse().fill(Self.rgb(0.35, 0.2, 0.05))
                                .frame(width: s * 0.11, height: s * 0.17)
                                .offset(x: side * s * 0.16, y: -s * 0.1)
                        }
                        Ellipse().fill(Self.rgb(0.45, 0.15, 0.1))
                            .frame(width: s * 0.2, height: s * 0.26)
                            .offset(y: s * 0.2)
                    }
                case .clap:
                    Image(systemName: "hands.clap.fill")
                        .resizable().scaledToFit()
                        .foregroundStyle(LinearGradient(colors: [Self.rgb(1, 0.85, 0.35), Self.rgb(1, 0.6, 0.15)], startPoint: .top, endPoint: .bottom))
                        .padding(s * 0.1)
                    ForEach([-1.0, 1.0], id: \.self) { side in
                        Path { p in
                            for i in 0..<3 {
                                let a = (-90 + side * (30 + Double(i) * 28)) * .pi / 180
                                p.move(to: CGPoint(x: s / 2 + cos(a) * s * 0.42, y: s / 2 + sin(a) * s * 0.42))
                                p.addLine(to: CGPoint(x: s / 2 + cos(a) * s * 0.52, y: s / 2 + sin(a) * s * 0.52))
                            }
                        }
                        .stroke(Self.rgb(1, 0.6, 0.15), style: StrokeStyle(lineWidth: s * 0.045, lineCap: .round))
                    }
                case .sparkle:
                    Image(systemName: "sparkles")
                        .resizable().scaledToFit()
                        .foregroundStyle(LinearGradient(colors: [Self.rgb(1, 0.85, 0.3), Self.rgb(1, 0.5, 0.85), Self.rgb(0.55, 0.75, 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .padding(s * 0.04)
                }
            }
            .frame(width: s, height: s)
            .shadow(color: kind.colors[0].opacity(0.45), radius: s * 0.06)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// 丸い顔の土台
    private struct Face<Content: View>: View {
        let size: CGFloat
        @ViewBuilder let content: Content

        var body: some View {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.92, blue: 0.45), Color(red: 1, green: 0.7, blue: 0.15)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: size * 0.6))
                    .padding(size * 0.04)
                content
            }
            .frame(width: size, height: size)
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
                Group {
                    if i.isMultiple(of: 4) {
                        SuperReactionIcon(kind: kind).frame(width: 26, height: 26)
                    } else {
                        Circle().fill(kind.colors[i % kind.colors.count]).frame(width: i.isMultiple(of: 3) ? 14 : 9)
                    }
                }
                .offset(x: spread ? cos(angle) * dist : 0, y: spread ? sin(angle) * dist : 0)
                .scaleEffect(spread ? 0.5 : 1)
                .opacity(spread ? 0 : 1)
            }
            SuperReactionIcon(kind: kind)
                .frame(width: 150, height: 150)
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
