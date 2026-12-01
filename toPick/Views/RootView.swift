import SwiftUI

struct RootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch session.phase {
            case .loading:
                SplashView()
            case .notConfigured:
                MessageScreen(
                    symbol: "wrench.and.screwdriver.fill",
                    title: "Firebase が未設定です",
                    message: "GoogleService-Info.plist を含めてビルドしてください。(GitHub Actions の Secret: GOOGLE_SERVICE_INFO_PLIST)"
                )
            case .failed(let message):
                MessageScreen(symbol: "wifi.exclamationmark", title: "接続できませんでした", message: message)
            case .signedOut:
                WelcomeView()
            case .ready:
                if session.needsDetails {
                    ProfileDetailsView()
                } else {
                    // アカウントが変わったら画面ごと作り直し、前のアカウントのデータを残さない
                    MainTabView()
                        .id(session.accountKey)
                }
            }
        }
        .animation(.smooth, value: session.phase)
        .overlay {
            if let slot = session.switchingTo {
                AccountSwitchOverlay(slot: slot)
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            }
        }
        .animation(.smooth(duration: 0.35), value: session.switchingTo?.id)
        .task { session.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { session.refreshDay() }
        }
    }
}

struct SplashView: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            LogoView()
                .frame(width: 180)
        }
    }
}

struct MessageScreen: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        }
    }
}

/// ロゴ: ファインダーの枠 + 傾いた「#」タグのマーク と「topick」の文字
struct LogoView: View {
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            HStack(spacing: h * 0.2) {
                BrandMark()
                    .frame(width: h, height: h)
                Text("topick")
                    .font(.system(size: h * 0.8, weight: .black, design: .rounded))
                    .tracking(-h * 0.02)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
            .frame(width: g.size.width, height: h)
        }
        .aspectRatio(3.9, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("topick")
    }
}

/// ブランドマーク (アプリアイコンと同じ図柄)
struct BrandMark: View {
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                ViewfinderCorners(length: s * 0.26)
                    .stroke(Color.brand, style: StrokeStyle(lineWidth: s * 0.09, lineCap: .round, lineJoin: .round))
                    .padding(s * 0.05)
                HashGlyph()
                    .fill(.white)
                    .frame(width: s * 0.3, height: s * 0.28)
                    .frame(width: s * 0.56, height: s * 0.36)
                    .background(Color.brand, in: RoundedRectangle(cornerRadius: s * 0.06, style: .continuous))
                    .rotationEffect(.degrees(-6))
            }
            .frame(width: s, height: s)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// カメラのファインダーのような四隅の線
struct ViewfinderCorners: Shape {
    let length: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + length))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + length, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - length, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + length))
        p.move(to: CGPoint(x: r.minX, y: r.maxY - length))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + length, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX - length, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - length))
        return p
    }
}

/// 太い「#」 (縦棒は少し傾ける)
struct HashGlyph: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let t = r.width * 0.2
        let slant = r.width * 0.07
        for x in [r.width * 0.32, r.width * 0.68] {
            p.move(to: CGPoint(x: r.minX + x + slant - t / 2, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + x + slant + t / 2, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + x - slant + t / 2, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + x - slant - t / 2, y: r.maxY))
            p.closeSubpath()
        }
        for y in [r.height * 0.3, r.height * 0.7] {
            p.addRoundedRect(in: CGRect(x: r.minX, y: r.minY + y - t / 2, width: r.width, height: t), cornerSize: CGSize(width: t / 3, height: t / 3))
        }
        return p
    }
}

/// アカウント切り替え中の演出
struct AccountSwitchOverlay: View {
    let slot: AccountSlot
    @State private var appeared = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                SlotAvatar(slot: slot, size: 104)
                    .overlay(Circle().strokeBorder(Color.brand, lineWidth: 3).padding(-6))
                    .scaleEffect(appeared ? 1 : 0.55)
                    .rotation3DEffect(.degrees(appeared ? 0 : -90), axis: (x: 0, y: 1, z: 0))
                    .blur(radius: appeared ? 0 : 10)
                VStack(spacing: 4) {
                    Text(slot.displayName ?? "新しいアカウント")
                        .font(.title2.weight(.bold))
                    if let handle = slot.handle {
                        Text("@\(handle)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)
            }
        }
        .onAppear {
            Haptics.soft()
            withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) { appeared = true }
        }
    }
}
