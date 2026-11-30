import SwiftUI

enum AppTab: Hashable {
    case timeline, messages, account, camera
}

struct CameraRequest: Identifiable {
    let id = UUID()
    var topic: Topic?
}

@MainActor
@Observable
final class AppRouter {
    var cameraRequest: CameraRequest?

    func openCamera(topic: Topic? = nil) {
        cameraRequest = CameraRequest(topic: topic)
    }
}

struct MainTabView: View {
    @Environment(SessionStore.self) private var session
    @State private var selection: AppTab = .timeline
    @State private var router = AppRouter()
    @State private var showEmailLinkSheet = false
    @State private var showAccounts = false
    @State private var lastAccountTap: Date?

    /// マイページタブのダブルタップ (選択中にもう一度タップ) を検出するための Binding
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { new in
                if new == .account {
                    let now = Date()
                    if selection == .account, let last = lastAccountTap, now.timeIntervalSince(last) < 0.4 {
                        lastAccountTap = nil
                        session.switchToPrevious()
                        return
                    }
                    lastAccountTap = now
                }
                selection = new
            }
        )
    }

    var body: some View {
        @Bindable var router = router
        TabView(selection: tabSelection) {
            Tab(value: AppTab.timeline) {
                TimelineView()
            } label: {
                Label {
                    Text("タイムライン")
                } icon: {
                    Image(systemName: selection == .timeline ? "rectangle.stack.fill" : "rectangle.stack")
                        .environment(\.symbolVariants, .none)
                }
            }

            Tab(value: AppTab.messages) {
                MessagesView()
            } label: {
                Label {
                    Text("メッセージ")
                } icon: {
                    Image(systemName: selection == .messages ? "paperplane.fill" : "paperplane")
                        .environment(\.symbolVariants, .none)
                }
            }
            .badge(session.unreadMessages)

            Tab(value: AppTab.account) {
                AccountView()
            } label: {
                Label {
                    Text("マイページ")
                } icon: {
                    Image(uiImage: TabAvatar.image(for: session.me, selected: selection == .account))
                }
            }

            Tab(value: AppTab.camera, role: .search) {
                Color.clear
            } label: {
                Label("カメラ", systemImage: "camera")
            }
        }
        .onChange(of: selection) { old, new in
            if new == .camera {
                selection = old == .camera ? .timeline : old
                router.openCamera()
            }
        }
        .fullScreenCover(item: $router.cameraRequest) { request in
            CameraScreen(initialTopic: request.topic)
                .presentationBackground(.clear)
        }
        .background {
            TabBarLongPress(title: "マイページ") { showAccounts = true }
                .frame(width: 0, height: 0)
        }
        .sheet(isPresented: $showAccounts) {
            AccountSwitcherSheet()
        }
        .sheet(isPresented: $showEmailLinkSheet) {
            EmailLinkView(initialLink: session.pendingEmailLink ?? "")
        }
        .onChange(of: session.pendingEmailLink) { _, link in
            if link != nil { showEmailLinkSheet = true }
        }
        .environment(router)
    }
}

/// タブバー用のアバター画像。選択時はアイコンから少し余白をあけたリングを描く
enum TabAvatar {
    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor
    static func image(for user: AppUser?, selected: Bool) -> UIImage {
        let key = "\(user?.id ?? "-")-\(user?.avatar?.count ?? 0)-\(user?.displayName ?? "")-\(selected)-\(UITraitCollection.current.userInterfaceStyle.rawValue)"
        if let hit = cache[key] { return hit }

        let size = CGSize(width: 30, height: 30)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let avatar = user?.avatar.flatMap { UIImage(data: $0) }
        let initial = String(user?.displayName.first ?? "?")

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let full = CGRect(origin: .zero, size: size)
            let inset: CGFloat = selected ? 4 : 3
            let avatarRect = full.insetBy(dx: inset, dy: inset)

            if selected {
                let ring = UIBezierPath(ovalIn: full.insetBy(dx: 0.9, dy: 0.9))
                ring.lineWidth = 1.8
                UIColor.label.setStroke()
                ring.stroke()
            }

            ctx.cgContext.saveGState()
            UIBezierPath(ovalIn: avatarRect).addClip()
            if let avatar {
                let s = max(avatarRect.width / avatar.size.width, avatarRect.height / avatar.size.height)
                let w = avatar.size.width * s, h = avatar.size.height * s
                avatar.draw(in: CGRect(x: avatarRect.midX - w / 2, y: avatarRect.midY - h / 2, width: w, height: h))
            } else {
                UIColor.systemGray4.setFill()
                UIRectFill(avatarRect)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 11, weight: .bold),
                    .foregroundColor: UIColor.label,
                ]
                let t = NSAttributedString(string: initial, attributes: attrs)
                let ts = t.size()
                t.draw(at: CGPoint(x: avatarRect.midX - ts.width / 2, y: avatarRect.midY - ts.height / 2))
            }
            ctx.cgContext.restoreGState()
        }.withRenderingMode(.alwaysOriginal)

        cache[key] = img
        return img
    }
}
