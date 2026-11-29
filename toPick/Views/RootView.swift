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
            case .needsProfile:
                ProfileSetupView()
            case .ready:
                MainTabView()
            }
        }
        .animation(.smooth, value: session.phase)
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
            .accessibilityLabel("toPick")
    }
}
