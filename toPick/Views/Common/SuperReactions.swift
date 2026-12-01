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
                    FireArt()
                case .laugh:
                    LaughArt()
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
                    ClapArt()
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

// MARK: - 描画の部品 (0〜1 の座標で描き、枠の大きさに合わせる)

enum PathCmd: Sendable {
    case m(CGFloat, CGFloat)
    case l(CGFloat, CGFloat)
    case q(CGFloat, CGFloat, CGFloat, CGFloat)
    case c(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
}

/// 0〜1 の座標の曲線を、枠いっぱいの大きさで描く図形 (ox, oy だけずらす)
struct UnitShape: Shape {
    let cmds: [PathCmd]
    var ox: CGFloat = 0
    var oy: CGFloat = 0

    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: r.minX + (x + ox) * r.width, y: r.minY + (y + oy) * r.height)
        }
        var path = Path()
        for cmd in cmds {
            switch cmd {
            case let .m(x, y): path.move(to: p(x, y))
            case let .l(x, y): path.addLine(to: p(x, y))
            case let .q(x1, y1, x, y): path.addQuadCurve(to: p(x, y), control: p(x1, y1))
            case let .c(x1, y1, x2, y2, x, y): path.addCurve(to: p(x, y), control1: p(x1, y1), control2: p(x2, y2))
            }
        }
        path.closeSubpath()
        return path
    }
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }

/// 縦のグラデーション (y0 で上の色、y1 で下の色)
private func vGradient(_ top: Color, _ bottom: Color, _ y0: CGFloat, _ y1: CGFloat) -> LinearGradient {
    LinearGradient(colors: [top, bottom], startPoint: UnitPoint(x: 0.5, y: y0), endPoint: UnitPoint(x: 0.5, y: y1))
}

/// ファイア: 外側の炎・内側の炎・芯の3層
private struct FireArt: View {
    static let outer: [PathCmd] = [
        .m(0.5, 0.96),
        .c(0.29, 0.96, 0.15, 0.81, 0.16, 0.62),
        .c(0.17, 0.47, 0.26, 0.38, 0.3, 0.24),
        .c(0.36, 0.31, 0.38, 0.38, 0.38, 0.45),
        .c(0.44, 0.33, 0.56, 0.2, 0.53, 0.04),
        .c(0.69, 0.14, 0.86, 0.36, 0.85, 0.61),
        .c(0.84, 0.82, 0.7, 0.96, 0.5, 0.96),
    ]
    static let inner: [PathCmd] = [
        .m(0.5, 0.93),
        .c(0.37, 0.93, 0.29, 0.84, 0.3, 0.73),
        .c(0.31, 0.62, 0.4, 0.56, 0.45, 0.43),
        .c(0.5, 0.52, 0.57, 0.53, 0.6, 0.47),
        .c(0.68, 0.57, 0.71, 0.65, 0.7, 0.74),
        .c(0.69, 0.85, 0.61, 0.93, 0.5, 0.93),
    ]
    static let core: [PathCmd] = [
        .m(0.5, 0.9),
        .c(0.42, 0.9, 0.38, 0.84, 0.39, 0.78),
        .c(0.4, 0.72, 0.46, 0.68, 0.5, 0.6),
        .c(0.55, 0.68, 0.61, 0.72, 0.61, 0.79),
        .c(0.61, 0.85, 0.57, 0.9, 0.5, 0.9),
    ]

    var body: some View {
        ZStack {
            UnitShape(cmds: Self.outer).fill(vGradient(rgb(255, 70, 40), rgb(255, 140, 30), 0.05, 0.95))
            UnitShape(cmds: Self.inner).fill(vGradient(rgb(255, 170, 30), rgb(255, 215, 60), 0.4, 0.95))
            UnitShape(cmds: Self.core).fill(vGradient(rgb(255, 240, 150), rgb(255, 252, 225), 0.6, 0.92))
        }
    }
}

/// 大笑い: 閉じた目・大きく開けた口 (歯と舌)・目尻からこぼれる涙
private struct LaughArt: View {
    static let mouth: [PathCmd] = [
        .m(0.25, 0.555),
        .q(0.5, 0.6, 0.75, 0.555),
        .c(0.745, 0.74, 0.64, 0.85, 0.5, 0.85),
        .c(0.36, 0.85, 0.255, 0.74, 0.25, 0.555),
    ]
    /// 先が上を向いたしずく (原点が中心)
    static let tear: [PathCmd] = [
        .m(0, -0.13),
        .c(0.03, -0.06, 0.075, -0.02, 0.075, 0.035),
        .c(0.075, 0.08, 0.04, 0.11, 0, 0.11),
        .c(-0.04, 0.11, -0.075, 0.08, -0.075, 0.035),
        .c(-0.075, -0.02, -0.03, -0.06, 0, -0.13),
    ]

    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            let ink = rgb(92, 50, 20)
            ZStack {
                Circle()
                    .fill(vGradient(rgb(255, 226, 100), rgb(255, 170, 40), 0.1, 0.95))
                    .padding(s * 0.05)
                // 目: 「∩」
                Path { p in
                    for cx in [0.34, 0.66] as [CGFloat] {
                        p.move(to: CGPoint(x: (cx - 0.085) * s, y: 0.43 * s))
                        p.addQuadCurve(to: CGPoint(x: (cx + 0.085) * s, y: 0.43 * s), control: CGPoint(x: cx * s, y: 0.3 * s))
                    }
                }
                .stroke(ink, style: StrokeStyle(lineWidth: s * 0.05, lineCap: .round))
                // 口 (上の歯と舌は口の形で切り抜く)
                ZStack(alignment: .top) {
                    rgb(110, 30, 25)
                    Rectangle().fill(.white).frame(height: s * 0.635)
                    Ellipse()
                        .fill(rgb(255, 100, 110))
                        .frame(width: s * 0.28, height: s * 0.2)
                        .position(x: s * 0.5, y: s * 0.82)
                }
                .frame(width: s, height: s)
                .clipShape(UnitShape(cmds: Self.mouth))
                // 涙 (先は目の方を向く)
                ForEach([-1, 1] as [CGFloat], id: \.self) { side in
                    let cx = 0.5 + side * 0.37
                    UnitShape(cmds: Self.tear, ox: cx, oy: 0.6)
                        .fill(vGradient(rgb(175, 228, 255), rgb(60, 140, 250), 0.46, 0.7))
                        .rotationEffect(.degrees(-Double(side) * 22), anchor: UnitPoint(x: cx, y: 0.6))
                }
            }
            .frame(width: s, height: s)
        }
    }
}

/// 拍手: 向かい合った2つの手 (指の線と親指) と、打ち合わせた時の線
private struct ClapArt: View {
    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                Hand(cx: 0.41, cy: 0.6, rot: 15, top: rgb(246, 192, 78), bottom: rgb(230, 145, 40), thumbSide: -1, s: s)
                Hand(cx: 0.59, cy: 0.62, rot: -15, top: rgb(255, 222, 112), bottom: rgb(248, 170, 52), thumbSide: 1, s: s)
                Path { p in
                    for side in [-1, 1] as [Double] {
                        for i in 0..<3 {
                            let a = (-90 + side * (32 + Double(i) * 24)) * .pi / 180
                            p.move(to: CGPoint(x: (0.5 + cos(a) * 0.34) * s, y: (0.44 + sin(a) * 0.34) * s))
                            p.addLine(to: CGPoint(x: (0.5 + cos(a) * 0.44) * s, y: (0.44 + sin(a) * 0.44) * s))
                        }
                    }
                }
                .stroke(rgb(255, 166, 44), style: StrokeStyle(lineWidth: s * 0.038, lineCap: .round))
            }
            .frame(width: s, height: s)
        }
    }

    private struct Hand: View {
        let cx, cy, rot: CGFloat
        let top, bottom: Color
        let thumbSide: CGFloat
        let s: CGFloat

        private static let w: CGFloat = 0.29
        private static let h: CGFloat = 0.5

        /// 指をそろえた手のひら (原点が中心)
        private static var palm: [PathCmd] {
            let w = Self.w, h = Self.h, r = w / 2
            return [
                .m(-w / 2, -h / 2 + r),
                .c(-w / 2, -h / 2 + r * 0.45, -r * 0.55, -h / 2, 0, -h / 2),
                .c(r * 0.55, -h / 2, w / 2, -h / 2 + r * 0.45, w / 2, -h / 2 + r),
                .l(w / 2, h / 2 - r),
                .c(w / 2, h / 2 - r * 0.45, r * 0.55, h / 2, 0, h / 2),
                .c(-r * 0.55, h / 2, -w / 2, h / 2 - r * 0.45, -w / 2, h / 2 - r),
            ]
        }

        var body: some View {
            let outline = rgb(196, 112, 30)
            let lw = s * 0.016
            let fillStyle = vGradient(top, bottom, cy - 0.25, cy + 0.25)
            ZStack {
                // 親指: 外側に沿って上を向く
                Capsule()
                    .fill(fillStyle)
                    .overlay(Capsule().stroke(outline, lineWidth: lw))
                    .frame(width: s * 0.105, height: s * 0.24)
                    .rotationEffect(.degrees(Double(thumbSide) * 38))
                    .position(x: (cx + thumbSide * (Self.w / 2 + 0.005)) * s, y: cy * s)
                UnitShape(cmds: Self.palm, ox: cx, oy: cy).fill(fillStyle)
                UnitShape(cmds: Self.palm, ox: cx, oy: cy).stroke(outline, lineWidth: lw)
                // 指の線
                Path { p in
                    for fx in [-Self.w / 6, Self.w / 6] {
                        p.move(to: CGPoint(x: (cx + fx) * s, y: (cy - Self.h / 2 + 0.045) * s))
                        p.addLine(to: CGPoint(x: (cx + fx) * s, y: (cy - Self.h / 2 + 0.17) * s))
                    }
                }
                .stroke(outline, style: StrokeStyle(lineWidth: s * 0.013, lineCap: .round))
            }
            .frame(width: s, height: s)
            .rotationEffect(.degrees(Double(rot)), anchor: UnitPoint(x: cx, y: cy))
        }
    }
}
