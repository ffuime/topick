import SwiftUI
import AVFoundation

struct CameraScreen: View {
    let initialTopic: Topic?
    /// 画面が円形に広がり始める位置
    var origin: UnitPoint = UnitPoint(x: 0.5, y: 0.5)

    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var camera = CameraController()

    @State private var captured: UIImage?
    @State private var selectedTopic: Topic?
    @State private var showTag = true
    @State private var caption = ""
    @State private var editingCaption = false
    @State private var withIds: Set<String> = []
    @State private var showWithPicker = false
    @State private var showTopics = false

    @State private var dragOffset: CGFloat = 0
    @State private var closing = false
    @State private var confirmDiscard = false
    @State private var frontFlash = false
    @State private var blink = false
    @State private var capturing = false
    @State private var sending = false
    @State private var errorMessage: String?
    @State private var pinchStart: CGFloat?
    @FocusState private var captionFocused: Bool
    @State private var visibility: PostVisibility = .public
    @State private var visibilityInitialized = false
    @State private var earnedCoins: Int?
    @State private var filter: PhotoFilter = .none
    @State private var filtered: UIImage?
    @State private var filterThumbs: [PhotoFilter: UIImage] = [:]
    @State private var lockedFilter: PhotoFilter?
    @State private var filterMessage: String?
    /// 撮影後は 2 段階: 写真とフィルター → (トーク画面のように横から重なる) トピック・一緒にいた人・公開範囲・送信
    @State private var step: ReviewStep = .edit
    /// 2段階目の画面の位置。0 = 表示中、1 = 右の画面外
    @State private var detailsHidden: CGFloat = 1
    /// 2段階目を指で動かしている間 (この間はボタンなどに反応しない)
    @State private var detailsDragging = false
    /// スワイプで動かした指を離した直後のタップを無視する期限
    /// (指を離した瞬間に、触り始めた場所のボタン (送信など) が押されないように)
    @State private var swipeGuardUntil: Date = .distantPast
    /// 1段階目の写真の幅 (2段階目の小さい写真に、タグとキャプションを同じ並びで縮めて載せるため)
    @State private var fullPhotoWidth: CGFloat = 0
    /// トピックのチップが左端までスクロールされているか (途中ならチップのスクロールを優先する)
    @State private var chipsAtStart = true
    @State private var chipsFrame: CGRect = .zero

    enum ReviewStep { case edit, details }

    private var inDetails: Bool { captured != nil && step == .details }

    init(initialTopic: Topic?, origin: UnitPoint = UnitPoint(x: 0.5, y: 0.5)) {
        self.initialTopic = initialTopic
        self.origin = origin
        _selectedTopic = State(initialValue: initialTopic)
    }

    var body: some View {
        GeometryReader { geo in
            let progress = min(max(dragOffset / max(geo.size.height, 1), 0), 1)
            layered(width: geo.size.width)
                .frame(width: geo.size.width, height: geo.size.height)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: dragOffset > 0 ? 44 : 0, style: .continuous))
                .scaleEffect(1 - progress * 0.18, anchor: .top)
                .offset(y: dragOffset * 0.85)
                .simultaneousGesture(dismissGesture(height: geo.size.height))
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .statusBarHidden(dragOffset == 0)
        .task { await camera.start() }
        .onAppear {
            if !visibilityInitialized {
                visibilityInitialized = true
                visibility = (session.me?.privateAccount ?? false) ? .friends : .public
            }
        }
        .overlay {
            if let coins = earnedCoins {
                CoinToast(coins: coins)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .onDisappear { camera.stop() }
        .onChange(of: captionFocused) { _, focused in
            if !focused && editingCaption { finishCaption() }
        }
        .sheet(isPresented: $showTopics) {
            TopicsSheet(mode: .pick) { topic in
                withAnimation(.snappy) { selectedTopic = topic }
            }
        }
        .sheet(isPresented: $showWithPicker) {
            NavigationStack {
                ScrollView {
                    FriendGrid(selection: $withIds)
                        .padding()
                }
                .navigationTitle("一緒にいた人")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完了", systemImage: "checkmark") { showWithPicker = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("撮影した写真を破棄しますか？", isPresented: $confirmDiscard) {
            Button("破棄して閉じる", role: .destructive) { close() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("投稿していない写真は保存されません。")
        }
        .alert("投稿できませんでした", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Layout

    /// 1段階目の上に、2段階目がトーク画面と同じように右から重なる
    private func layered(width: CGFloat) -> some View {
        let shown = inDetails ? 1 - detailsHidden : 0
        return ZStack {
            content
                .offset(x: -width * 0.3 * shown)
                .overlay {
                    Color.black.opacity(0.4 * shown)
                        .allowsHitTesting(false)
                }
            if inDetails {
                detailsPage
                    .frame(width: width)
                    .background(Color.black)
                    .shadow(color: .black.opacity(detailsHidden > 0 ? 0.5 : 0), radius: 16, x: -2)
                    .offset(x: width * detailsHidden)
                    .simultaneousGesture(detailsSwipe(width: width))
                    .zIndex(1)
            }
        }
        .coordinateSpace(.named("camera"))
    }

    private func openDetails() {
        finishCaption()
        Haptics.tap()
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            detailsHidden = 1
            step = .details
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.smooth(duration: 0.4)) { detailsHidden = 0 }
        }
    }

    /// スワイプ中、またはスワイプを終えた直後 (このタッチではボタンを押さない)
    private var swipeBlocked: Bool { detailsDragging || Date.now < swipeGuardUntil }

    private func closeDetails() {
        withAnimation(.smooth(duration: 0.32)) {
            detailsHidden = 1
        } completion: {
            if detailsHidden >= 1 { step = .edit }
            swipeGuardUntil = max(swipeGuardUntil, .now.addingTimeInterval(0.15))
        }
    }

    /// 2段階目のどこからでも右へスワイプで1段階目へ戻る (トーク画面の戻り方と同じ)
    private func detailsSwipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .named("camera"))
            .onChanged { value in
                guard !sending else { return }
                if !detailsDragging {
                    let dx = value.translation.width, dy = value.translation.height
                    // 右向きの横スワイプだけ。スクロール途中のチップの上では、チップのスクロールを優先
                    guard dx > 0, dx > abs(dy) * 1.2 else { return }
                    if chipsFrame.contains(value.startLocation) && !chipsAtStart { return }
                    detailsDragging = true
                }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    detailsHidden = min(max(value.translation.width / width, 0), 1)
                }
            }
            .onEnded { value in
                guard detailsDragging else { return }
                detailsDragging = false
                swipeGuardUntil = .now.addingTimeInterval(0.5)
                if detailsHidden > 0.35 || value.predictedEndTranslation.width > width * 0.5 {
                    closeDetails()
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) { detailsHidden = 0 }
                }
            }
    }

    /// 2段階目: 小さい写真・トピック・一緒にいた人・公開範囲・送信
    private var detailsPage: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    guard !swipeBlocked else { return }
                    Haptics.tap()
                    closeDetails()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("戻る")
                Spacer()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)

            detailsPhoto
            detailsControls
            Spacer(minLength: 0)
        }
        .safeAreaPadding(.top, 54)
        .safeAreaPadding(.bottom, 30)
        // 指で動かしている間は、ボタンやメニューに反応しない
        .allowsHitTesting(!detailsDragging)
        .contentShape(Rectangle())
    }

    /// 2段階目の小さい写真 (タグとキャプションは1段階目の大きさで並べてから縮める)
    private var detailsPhoto: some View {
        Color.black
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let captured {
                    Image(uiImage: filtered ?? captured)
                        .resizable()
                        .scaledToFill()
                }
            }
            .overlay {
                GeometryReader { g in
                    let w = g.size.width
                    let full = fullPhotoWidth > 0 ? fullPhotoWidth : w
                    decorations
                        .frame(width: full, height: full * 4 / 3)
                        .scaleEffect(w / full)
                        .frame(width: w, height: g.size.height)
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .frame(maxHeight: 300)
            .padding(.horizontal, 10)
    }

    private var content: some View {
        VStack(spacing: 14) {
            topBar
            photoArea
                .layoutPriority(1)
            if captured == nil {
                captureControls
            } else {
                reviewControls
            }
            Spacer(minLength: 0)
        }
        .safeAreaPadding(.top, 54)
        .safeAreaPadding(.bottom, 30)
        .overlay {
            if frontFlash {
                Color.white.ignoresSafeArea()
            }
        }
        .overlay {
            Color.black.opacity(blink ? 0.85 : 0)
                .allowsHitTesting(false)
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                requestClose()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("閉じる")

            Spacer()

            if let topic = selectedTopic, captured == nil {
                Text("#\(topic.title)")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity.combined(with: .scale))
            }

            Spacer()

            if captured == nil {
                Button {
                    showTopics = true
                } label: {
                    Image(systemName: "doc.questionmark.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("今日のトピック")
            } else {
                // 撮影後はトピックボタンを出さない (中央をそろえるための余白)
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var photoArea: some View {
        Color.black
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let captured {
                    Image(uiImage: filtered ?? captured)
                        .resizable()
                        .scaledToFill()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard step == .edit else { return }
                            withAnimation(.smooth) { editingCaption = true }
                            Task {
                                try? await Task.sleep(for: .milliseconds(60))
                                captionFocused = true
                            }
                        }
                } else {
                    livePreview
                }
            }
            .overlay { if captured != nil { reviewOverlay } }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fullPhotoWidth = $0 }
            .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var livePreview: some View {
        switch camera.isAuthorized {
        case .some(false):
            VStack(spacing: 12) {
                Image(systemName: "camera.fill").font(.largeTitle)
                Text("カメラへのアクセスが許可されていません")
                    .font(.subheadline)
                Button("設定を開く") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.glass)
            }
            .foregroundStyle(.white)
        default:
            GeometryReader { geo in
                CameraPreview(session: camera.session)
                    .contentShape(Rectangle())
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                if pinchStart == nil { pinchStart = camera.zoom }
                                camera.setZoom((pinchStart ?? 1) * value.magnification)
                            }
                            .onEnded { _ in pinchStart = nil }
                    )
                    .onTapGesture { location in
                        let p = CGPoint(x: location.y / geo.size.height, y: 1 - location.x / geo.size.width)
                        camera.focus(at: p)
                    }
            }
            .overlay(alignment: .bottom) {
                zoomSelector.padding(.bottom, 14)
            }
        }
    }

    private var zoomSelector: some View {
        HStack(spacing: 4) {
            ForEach(camera.zoomPresets, id: \.self) { preset in
                let active = isActivePreset(preset)
                Button {
                    Haptics.tap()
                    camera.rampZoom(to: preset)
                } label: {
                    Text(active ? zoomLabel(camera.zoom) + "×" : zoomLabel(preset))
                        .font(.system(size: active ? 13 : 11, weight: .bold))
                        .foregroundStyle(active ? .yellow : .white)
                        .frame(width: 38, height: 38)
                        .background(.black.opacity(active ? 0.55 : 0.3), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
    }

    private func isActivePreset(_ preset: CGFloat) -> Bool {
        let presets = camera.zoomPresets
        guard let idx = presets.firstIndex(of: preset) else { return false }
        let next = idx + 1 < presets.count ? presets[idx + 1] : .infinity
        return camera.zoom >= preset - 0.01 && camera.zoom < next - 0.01
    }

    private func zoomLabel(_ z: CGFloat) -> String {
        if abs(z - z.rounded()) < 0.05 { return String(Int(z.rounded())) }
        return String(format: "%.1f", z)
    }

    private var captureControls: some View {
        HStack {
            Button {
                Haptics.tap()
                camera.flash = camera.flash == .off ? .on : .off
            } label: {
                Image(systemName: camera.flash == .on ? "bolt.fill" : "bolt.slash.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(camera.flash == .on ? .yellow : .white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("フラッシュ")

            Spacer()

            Button {
                shoot()
            } label: {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 5)
                        .frame(width: 82, height: 82)
                    Circle().fill(.white)
                        .frame(width: capturing ? 58 : 66, height: capturing ? 58 : 66)
                }
                .animation(.snappy, value: capturing)
            }
            .buttonStyle(.plain)
            .disabled(capturing || camera.isAuthorized != true)
            .accessibilityLabel("撮影")

            Spacer()

            Button {
                Haptics.tap()
                withAnimation(.smooth) { camera.switchCamera() }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("カメラを切り替え")
        }
        .padding(.horizontal, 36)
        .padding(.top, 8)
    }

    // MARK: - Review

    private var reviewOverlay: some View {
        ZStack {
            if editingCaption {
                Color.black.opacity(0.35)
                    .onTapGesture { finishCaption() }
            }

            // キャプションを入力中
            if editingCaption {
                TextField("キャプションを追加", text: $caption, axis: .vertical)
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(1...3)
                    .focused($captionFocused)
                    .submitLabel(.done)
                    .padding(.horizontal, 36)
                    .offset(y: -40)
                    .onChange(of: caption) { _, new in
                        if new.contains("\n") {
                            caption = new.replacingOccurrences(of: "\n", with: "")
                            finishCaption()
                        }
                        if caption.count > 60 { caption = String(caption.prefix(60)) }
                    }
            } else {
                decorations
                    .allowsHitTesting(false)
            }

            // 取り直す
            if !editingCaption {
                Button {
                    retake()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .accessibilityLabel("取り直す")
            }
        }
    }

    /// 写真に重ねるキャプションとタグ (表示用)
    private var decorations: some View {
        ZStack {
            Group {
                if !caption.isEmpty {
                    CaptionText(text: caption)
                } else if !inDetails {
                    Label("タップしてキャプション", systemImage: "character.cursor.ibeam")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.3), in: Capsule())
                }
            }
            .offset(y: 56)

            if showTag, let topic = selectedTopic {
                TopicTag(title: topic.title, style: TagStyle.from(session.me?.tagStyle))
                    .padding(.leading, 16)
                    .padding(.bottom, 28)
                    .padding(.trailing, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
    }

    /// 2段階目の「一緒にいた人」と「公開範囲」
    private var optionsCard: some View {
        VStack(spacing: 0) {
            Button {
                showWithPicker = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.2.fill")
                        .frame(width: 24)
                    Text("一緒にいた人")
                    Spacer(minLength: 8)
                    if withIds.isEmpty {
                        Text("なし").foregroundStyle(.white.opacity(0.55))
                    } else {
                        HStack(spacing: -8) {
                            ForEach(Array(withIds.prefix(4)), id: \.self) { id in
                                UserAvatar(id: id, size: 24)
                                    .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 1.5))
                            }
                        }
                        if withIds.count > 4 {
                            Text("+\(withIds.count - 4)").foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().overlay(.white.opacity(0.12)).padding(.leading, 52)

            HStack(spacing: 12) {
                Image(systemName: visibility.symbol)
                    .frame(width: 24)
                    .contentTransition(.symbolEffect(.replace))
                Text("公開範囲")
                Spacer(minLength: 8)
                // メニューは「公開 / 友だちのみ / 自分のみ」の部分だけ
                Menu {
                    Picker("公開範囲", selection: $visibility) {
                        ForEach(PostVisibility.allCases) { v in
                            Label(v.label, systemImage: v.symbol).tag(v)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(visibility.label)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
                }
                .menuOrder(.fixed)
                .buttonStyle(.plain)
                .accessibilityLabel("公開範囲: \(visibility.label)")
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(.horizontal, 16)
    }

    /// 1段階目: フィルターと「次へ」
    private var reviewControls: some View {
        VStack(spacing: 18) {
            filterStrip
            bigButton(title: "次へ", symbol: "arrow.right") { openDetails() }
        }
    }

    /// 2段階目: トピック・#タグ表示・一緒にいた人・公開範囲・送信
    private var detailsControls: some View {
        VStack(spacing: 14) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    topicChip(nil)
                    ForEach(session.pickableTopics) { topic in
                        topicChip(topic)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.x + geo.contentInsets.leading <= 1
            } action: { _, atStart in
                chipsAtStart = atStart
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("camera")) } action: { chipsFrame = $0 }

            if selectedTopic != nil {
                Toggle(isOn: $showTag.animation(.snappy)) {
                    Label("写真に #タグ を表示", systemImage: "number")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                }
                .tint(Color.brand)
                .padding(.horizontal, 22)
            }

            optionsCard

            bigButton(title: "送信", symbol: "paperplane.fill", rotate: true, busy: sending) { send() }
                .disabled(sending)
        }
    }

    private func bigButton(title: String, symbol: String, rotate: Bool = false, busy: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            guard !swipeBlocked else { return }
            action()
        } label: {
            HStack(spacing: 12) {
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Text(title)
                        .font(.system(size: 26, weight: .heavy))
                    Image(systemName: symbol)
                        .font(.system(size: 24, weight: .bold))
                        .rotationEffect(.degrees(rotate ? 45 : 0))
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, 16)
    }

    // MARK: - Filters

    private var filterStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(PhotoFilter.allCases) { f in
                    filterChip(f)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .alert(
            lockedFilter.map { "「\($0.name)」を \($0.price) コインで解放しますか？" } ?? "",
            isPresented: Binding(get: { lockedFilter != nil }, set: { if !$0 { lockedFilter = nil } })
        ) {
            Button("解放") { unlock() }
            Button("キャンセル", role: .cancel) { lockedFilter = nil }
        } message: {
            Text("所持コイン: \(session.me?.coins ?? 0) 枚")
        }
        .alert(filterMessage ?? "", isPresented: Binding(get: { filterMessage != nil }, set: { if !$0 { filterMessage = nil } })) {
            Button("OK") {}
        }
    }

    private func filterChip(_ f: PhotoFilter) -> some View {
        let owned = session.me?.owns(f.product) ?? (f.price == 0)
        let selected = filter == f
        return Button {
            Haptics.tap()
            if owned { select(f) } else { lockedFilter = f }
        } label: {
            VStack(spacing: 4) {
                Color.black
                    .frame(width: 46, height: 60)
                    .overlay {
                        if let thumb = filterThumbs[f] {
                            Image(uiImage: thumb).resizable().scaledToFill()
                        }
                    }
                    .overlay {
                        if !owned {
                            ZStack {
                                Color.black.opacity(0.45)
                                VStack(spacing: 2) {
                                    Image(systemName: "lock.fill").font(.system(size: 11, weight: .bold))
                                    Text("\(f.price)").font(.system(size: 10, weight: .heavy)).monospacedDigit()
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? Color.brand : .clear, lineWidth: 2.5)
                    }
                Text(f.name)
                    .font(.system(size: 10, weight: selected ? .bold : .medium))
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.75))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(owned ? f.name : "\(f.name) (\(f.price) コインで解放)")
    }

    private func select(_ f: PhotoFilter) {
        filter = f
        guard let captured else { return }
        if f == .none {
            withAnimation(.smooth(duration: 0.2)) { filtered = nil }
            return
        }
        Task {
            let out = await Task.detached(priority: .userInitiated) { f.apply(captured) }.value
            if filter == f { withAnimation(.smooth(duration: 0.2)) { filtered = out } }
        }
    }

    private func unlock() {
        guard let f = lockedFilter, let me = session.me else { return }
        lockedFilter = nil
        guard (me.coins ?? 0) >= f.price else {
            filterMessage = "コインが足りません (あと \(f.price - (me.coins ?? 0)) 枚)"
            return
        }
        Task {
            do {
                try await ShopService.buy(f.product, me: me)
                Haptics.success()
                select(f)
            } catch {
                filterMessage = error.localizedDescription
            }
        }
    }

    private func makeFilterThumbs(_ image: UIImage) {
        Task {
            let thumbs = await Task.detached(priority: .utility) { () -> [PhotoFilter: UIImage] in
                let small = ImageCodec.resize(image, maxSide: 180)
                var out: [PhotoFilter: UIImage] = [:]
                for f in PhotoFilter.allCases { out[f] = f.apply(small) }
                return out
            }.value
            filterThumbs = thumbs
        }
    }

    private func topicChip(_ topic: Topic?) -> some View {
        let selected = selectedTopic?.id == topic?.id
        return Button {
            guard !swipeBlocked else { return }
            Haptics.tap()
            withAnimation(.snappy) { selectedTopic = topic }
        } label: {
            HStack(spacing: 6) {
                if let topic {
                    DifficultyBadge(difficulty: topic.difficulty)
                    Text(topic.title)
                } else {
                    Text("トピックなし")
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(selected ? .black : .white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(selected ? Color.white : Color.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func dismissGesture(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard !captionFocused, pinchStart == nil, !closing else { return }
                let dy = value.translation.height
                if dragOffset > 0 || (dy > 0 && abs(dy) > abs(value.translation.width) * 1.2) {
                    dragOffset = max(dy, 0)
                }
            }
            .onEnded { value in
                guard dragOffset > 0 else { return }
                if dragOffset > 140 || value.predictedEndTranslation.height > 520 {
                    if needsDiscardConfirm {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { dragOffset = 0 }
                        confirmDiscard = true
                    } else {
                        close(from: height)
                    }
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { dragOffset = 0 }
                }
            }
    }

    /// 撮影後 (未投稿) に閉じる時は確認する
    private var needsDiscardConfirm: Bool { captured != nil && !sending }

    private func requestClose() {
        if needsDiscardConfirm {
            confirmDiscard = true
        } else {
            close()
        }
    }

    private func close(from height: CGFloat? = nil) {
        guard !closing else { return }
        closing = true
        camera.stop()
        if let height {
            withAnimation(.easeOut(duration: 0.22)) { dragOffset = height * 1.2 }
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { dismiss() }
            }
        } else {
            dismiss()
        }
    }

    private func shoot() {
        guard !capturing else { return }
        capturing = true
        Haptics.tap()
        Task {
            let useFrontFlash = camera.flash == .on && camera.position == .front
            if useFrontFlash {
                frontFlash = true
                try? await Task.sleep(for: .milliseconds(320))
            }
            let image = await camera.capture()
            frontFlash = false
            withAnimation(.linear(duration: 0.06)) { blink = true }
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.easeOut(duration: 0.2)) { blink = false }
            if let image {
                filter = .none
                filtered = nil
                filterThumbs = [:]
                step = .edit
                detailsHidden = 1
                withAnimation(.smooth) { captured = image }
                makeFilterThumbs(image)
                camera.stop()
            } else {
                errorMessage = "撮影に失敗しました。もう一度お試しください。"
            }
            capturing = false
        }
    }

    private func retake() {
        Haptics.tap()
        filter = .none
        filtered = nil
        withAnimation(.smooth) {
            captured = nil
            caption = ""
            editingCaption = false
            step = .edit
        }
        Task { await camera.start() }
    }

    private func finishCaption() {
        captionFocused = false
        withAnimation(.smooth) {
            editingCaption = false
            caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func send() {
        guard !swipeBlocked, step == .details, detailsHidden == 0 else { return }
        guard let original = captured, let me = session.me else { return }
        let image = filter == .none ? original : (filtered ?? filter.apply(original))
        finishCaption()
        sending = true
        Task {
            do {
                let coins = try await PostService.create(
                    image: image,
                    topic: selectedTopic,
                    showTag: showTag,
                    caption: caption,
                    withIds: Array(withIds),
                    visibility: visibility,
                    me: me
                )
                Haptics.success()
                session.feedVersion += 1
                if coins > 0 {
                    // もらえたコインを少し見せてから閉じる
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { earnedCoins = coins }
                    try? await Task.sleep(for: .milliseconds(1100))
                }
                close()
            } catch {
                errorMessage = error.localizedDescription
            }
            sending = false
        }
    }
}

/// AVCaptureVideoPreviewLayer を表示するビュー
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// 背景なし。押した時に縮んで少し薄くなるだけのボタン
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .medium), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

/// 投稿でもらえたコインの表示
struct CoinToast: View {
    let coins: Int
    @State private var bounce = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "dollarsign.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.yellow, .orange)
                .symbolEffect(.bounce, value: bounce)
            Text("+\(coins) コイン")
                .font(.title2.weight(.heavy))
                .foregroundStyle(.white)
            Text("お題クリア！")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(28)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .onAppear { bounce.toggle() }
    }
}
