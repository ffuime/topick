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

struct LogoView: View {
    var body: some View {
        Image("Logo")
            .resizable()
            .renderingMode(.template)
            .aspectRatio(724.0 / 224.0, contentMode: .fit)
            .foregroundStyle(.primary)
            .accessibilityLabel("topick")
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
