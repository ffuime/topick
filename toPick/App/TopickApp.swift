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

    init() {
        FirebaseBootstrap.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(UserCache.shared)
                .onOpenURL { url in
                    session.receivedURL(url)
                }
        }
    }
}
