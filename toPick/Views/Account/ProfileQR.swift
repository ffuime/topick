import SwiftUI
import AVFoundation
import CoreImage.CIFilterBuiltins

/// プロフィールのリンク (ffui.me/topick?u=ハンドル) とアプリ内リンク (topick://u/ハンドル)
@MainActor
enum ProfileLink {
    static func web(_ handle: String) -> URL {
        var c = URLComponents(string: "https://ffui.me/topick")!
        c.queryItems = [URLQueryItem(name: "u", value: handle)]
        return c.url!
    }

    /// リンクからハンドルを取り出す (Web のリンク・アプリのリンクどちらも)
    static func handle(from url: URL) -> String? {
        let raw: String?
        if url.scheme == "topick" {
            // topick://u/ハンドル
            raw = url.host == "u" ? url.pathComponents.dropFirst().first : nil
        } else if let host = url.host, host.hasSuffix("ffui.me"), url.path.hasPrefix("/topick") {
            raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "u" }?.value
        } else {
            raw = nil
        }
        guard let raw else { return nil }
        let h = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        return SessionStore.isValidHandle(h) ? h : nil
    }
}

enum QRCode {
    static func image(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// 自分の QR コードと、QR コードの読み取り
struct ProfileQRSheet: View {
    enum Tab: Hashable, Identifiable {
        case mine, scan
        var id: Self { self }
    }

    @Environment(SessionStore.self) private var session
    @Environment(UserCache.self) private var users
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Tab

    init(tab: Tab = .mine) {
        _tab = State(initialValue: tab)
    }
    @State private var path = NavigationPath()
    @State private var scanError: String?
    @State private var copied = false

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 20) {
                Picker("表示", selection: $tab) {
                    Text("マイQRコード").tag(Tab.mine)
                    Text("読み取る").tag(Tab.scan)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)

                if tab == .mine {
                    mine
                } else {
                    scanner
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .navigationTitle("QRコード")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
            .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
            .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
            .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
        }
    }

    @ViewBuilder
    private var mine: some View {
        if let me = session.me {
            let link = ProfileLink.web(me.handle)
            VStack(spacing: 16) {
                VStack(spacing: 14) {
                    AvatarView(user: me, size: 64)
                    VStack(spacing: 2) {
                        Text(me.displayName).font(.headline)
                        Text("@\(me.handle)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let qr = QRCode.image(link.absoluteString) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 210, height: 210)
                            .padding(12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .padding(.horizontal, 24)

                Text("読み取ると、あなたのページが開きます")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    ShareLink(item: link, message: Text("topick で @\(me.handle) を見つけてね！")) {
                        Label("リンクを共有", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.glass)
                    Button {
                        UIPasteboard.general.url = link
                        Haptics.success()
                        withAnimation(.snappy) { copied = true }
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            withAnimation(.snappy) { copied = false }
                        }
                    } label: {
                        Label(copied ? "コピーしました" : "リンクをコピー", systemImage: copied ? "checkmark" : "link")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.glass)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    private var scanner: some View {
        VStack(spacing: 14) {
            QRScannerView { text in
                handleScanned(text)
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(.white.opacity(0.6), lineWidth: 2)
                    .padding(40)
            }
            .padding(.horizontal, 24)

            Text(scanError ?? "友だちの topick の QR コードを枠に合わせてください")
                .font(.footnote)
                .foregroundStyle(scanError == nil ? Color.secondary : Color.red)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }

    private func handleScanned(_ text: String) {
        guard path.isEmpty else { return }
        guard let url = URL(string: text), let handle = ProfileLink.handle(from: url) else {
            scanError = "topick の QR コードではありません"
            return
        }
        Task {
            do {
                let user = try await users.user(handle: handle)
                Haptics.success()
                scanError = nil
                path.append(UserRoute(id: user.uid))
            } catch {
                scanError = "@\(handle) は見つかりませんでした"
            }
        }
    }
}

/// カメラで QR コードを読み取る
struct QRScannerView: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let vc = ScannerController()
        vc.onFound = onFound
        return vc
    }

    func updateUIViewController(_ vc: ScannerController, context: Context) {
        vc.onFound = onFound
    }

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onFound: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var last: (String, Date)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            view.layer.addSublayer(layer)
            preview = layer
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
        }

        nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let code = objects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first?.stringValue else { return }
            MainActor.assumeIsolated {
                // 同じコードを続けて何度も処理しない
                if let last, last.0 == code, Date().timeIntervalSince(last.1) < 2 { return }
                last = (code, Date())
                onFound?(code)
            }
        }
    }
}

/// リンクから開いたプロフィール
struct LinkedProfileSheet: View {
    let uid: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ProfileView(uid: uid)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("閉じる", systemImage: "xmark") { dismiss() }
                    }
                }
                .navigationDestination(for: UserRoute.self) { ProfileView(uid: $0.id) }
                .navigationDestination(for: TopicRoute.self) { TopicPostsView(route: $0) }
                .navigationDestination(for: PostListRoute.self) { PostPagerView(route: $0) }
                .navigationDestination(for: PostRoute.self) { PostDetailView(postId: $0.id) }
        }
    }
}
