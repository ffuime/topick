import SwiftUI
import FirebaseCore

enum FirebaseBootstrap {
    static private(set) var isConfigured = false

    static func configure() {
        guard !isConfigured,
              Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
        isConfigured = true
    }
}

@main
struct TopickApp: App {
    @State private var session = SessionStore()
    /// 0: システム / 1: ライト / 2: ダーク
    @AppStorage("appearance") private var appearance = 0

    init() {
        FirebaseBootstrap.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(UserCache.shared)
                .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
                .onOpenURL { url in
                    session.receivedURL(url)
                }
        }
    }
}
