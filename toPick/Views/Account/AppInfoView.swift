import SwiftUI
import FirebaseFirestore

/// 設定 > アプリ情報
struct AppInfoView: View {
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-" }
    private var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-" }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    LogoView()
                        .frame(width: 170)
                    Text("みんなに同じお題が届く写真SNS")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                LabeledContent("バージョン", value: version)
                LabeledContent("ビルド", value: build)
            }

            Section {
                NavigationLink {
                    ChangelogView()
                } label: {
                    Label("更新履歴", systemImage: "clock.arrow.circlepath")
                }
                NavigationLink {
                    LegalTextView(title: "利用規約", sections: LegalText.terms)
                } label: {
                    Label("利用規約", systemImage: "doc.text")
                }
                NavigationLink {
                    LegalTextView(title: "プライバシーポリシー", sections: LegalText.privacy)
                } label: {
                    Label("プライバシーポリシー", systemImage: "hand.raised")
                }
            }

            Section {
                NavigationLink {
                    ContactView()
                } label: {
                    Label("お問い合わせ", systemImage: "envelope")
                }
            }

            Section {
                Text("運営: topick運営")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("ライセンス") {
                Text("スーパーリアクションの絵文字: Fluent Emoji (Animated)\nCopyright (c) Microsoft Corporation. MIT License")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("アプリ情報")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 更新履歴

struct ChangelogEntry: Identifiable {
    let id = UUID()
    /// バージョン: 大きな変更.大きな機能追加.小さな追加・修正
    let version: String
    let date: String
    let title: String
    let items: [String]
}

struct ChangelogView: View {
    static let entries: [ChangelogEntry] = [
        ChangelogEntry(version: "1.3.2", date: "2026年12月2日", title: "新しいロゴと修正", items: [
            "手描きのラフを清書した、タイトル付きの新しいロゴ「[# topick]」を起動画面・タイムラインの一番上・アプリ情報に",
            "アイコンのタグをもう少し横長に",
            "撮影後の2段階目をスワイプで閉じた時に、指を置いた場所のボタン (送信など) が押されてしまう不具合を修正",
        ]),
        ChangelogEntry(version: "1.3.1", date: "2026年12月2日", title: "使い心地の改善", items: [
            "撮影後の2段階目を、トーク画面と同じように横から重ねて開くように。どこからでも右へスワイプで戻れる",
            "公開範囲のメニューを、上から「公開・友だちのみ・自分のみ」の順に",
            "スーパーリアクションを動く絵文字 (Fluent Emoji) に変更し、1回 5 コインで送る方式に",
            "写真の上の #タグ が「…」で省略されないように",
            "ライトモードのマイページを明るい背景と黒い文字に",
            "ショップに目次を追加",
        ]),
        ChangelogEntry(version: "1.3.0", date: "2026年12月2日", title: "共有と着せ替え", items: [
            "QRコードとリンクでプロフィールを共有・友だちを追加",
            "マイページの背景テーマ (自分の写真・オーロラ・星空など)",
            "スーパーリアクション",
            "公開範囲に「自分のみ」を追加",
            "タグのデザインとプロフィールの枠を追加",
            "思い出カレンダーを左右スワイプで前後の月へ",
            "トピック一覧でも引っぱって +α トピックを表示",
            "アイコンを新しいデザインに",
        ]),
        ChangelogEntry(version: "1.2.1", date: "2026年12月1日", title: "見やすさの改善", items: [
            "マイページ・トピック・カレンダーから開いた投稿を上下スクロールで前後へ移動",
            "コイン画面をショップ中心に変更。獲得・使用の履歴は別画面に",
            "設定に「アプリ情報」と「お問い合わせ」を追加",
        ]),
        ChangelogEntry(version: "1.2.0", date: "2026年12月1日", title: "ショップと安全機能", items: [
            "コインショップ (タグのデザイン・プロフィールの枠・ストリーク保護)",
            "撮影フィルター (一部はコインで解放)",
            "思い出カレンダー",
            "トピックのページ (#タグから同じお題の写真を一覧)",
            "ブロック・ミュート、アカウントの削除",
            "コメントからメッセージで返信",
        ]),
        ChangelogEntry(version: "1.1.1", date: "2026年12月1日", title: "画像と表示の改善", items: [
            "投稿の画像を軽量なプレビューで表示し、拡大した時に原寸を読み込むように",
            "原寸の画像は30日後に自動で削除",
            "所持コインの枚数と獲得履歴を表示",
            "他の人の友だち一覧を表示 (非公開アカウントを除く)",
        ]),
        ChangelogEntry(version: "1.1.0", date: "2026年12月1日", title: "コインとチャレンジ", items: [
            "チャレンジとコインを追加",
            "投稿の公開範囲を選べるように",
            "すべて / 友だち を横スワイプで切り替え",
            "ハンドルとパスワードでのログイン、複数アカウントの切り替え",
        ]),
        ChangelogEntry(version: "1.0.0", date: "2026年11月30日", title: "最初のリリース", items: [
            "毎日みんなに同じトピックが届く写真SNSとして公開",
            "撮影・投稿、リアクション、コメント、メッセージ、友だち",
        ]),
    ]

    var body: some View {
        List {
            ForEach(Self.entries) { entry in
                Section {
                    ForEach(entry.items, id: \.self) { item in
                        Label {
                            Text(item).font(.subheadline)
                        } icon: {
                            Circle().fill(Color.brand).frame(width: 6, height: 6)
                        }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(entry.version)  \(entry.title)").font(.headline).foregroundStyle(.primary)
                        Text(entry.date).font(.caption)
                    }
                    .textCase(nil)
                }
            }
        }
        .navigationTitle("更新履歴")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 規約

struct LegalSection: Identifiable {
    var id: String { heading }
    let heading: String
    let body: String
}

struct LegalTextView: View {
    let title: String
    let sections: [LegalSection]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(sections) { s in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(s.heading).font(.headline)
                        Text(s.body)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("制定日: 2026年12月1日\ntopick運営")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum LegalText {
    static let terms: [LegalSection] = [
        LegalSection(heading: "第1条 (適用)", body: "この利用規約 (以下「本規約」) は、topick運営 (以下「運営」) が提供する写真共有アプリ「topick」(以下「本サービス」) の利用条件を定めるものです。本サービスを利用した時点で、本規約に同意したものとみなします。"),
        LegalSection(heading: "第2条 (アカウント)", body: "利用者は、ハンドルとパスワードを自分の責任で管理してください。パスワードを設定していないアカウントは、その端末からのみ利用でき、アプリを削除したりログアウトしたりすると再びログインできなくなります。アカウントを第三者に譲渡・貸与することはできません。"),
        LegalSection(heading: "第3条 (投稿)", body: "投稿した写真・キャプション・コメント・メッセージ等の著作権は投稿者に帰属します。投稿者は、本サービスの提供に必要な範囲 (表示・保存・縮小画像の作成など) で、運営がこれらを無償で利用することを許諾します。投稿は、選んだ公開範囲に応じて他の利用者に表示されます。"),
        LegalSection(heading: "第4条 (禁止事項)", body: "次の行為を禁止します。\n・法令または公序良俗に反する行為\n・他人の権利 (著作権・肖像権・プライバシー等) を侵害する行為\n・他人を誹謗中傷し、嫌がらせをする行為\n・わいせつ・暴力的な内容、その他不快感を与える内容の投稿\n・本人の同意なく他人を撮影・掲載する行為\n・なりすまし、虚偽の情報の登録\n・不正な手段でコインやアイテムを取得する行為\n・本サービスの運営を妨げる行為、不正アクセス\n・その他、運営が不適切と判断する行為"),
        LegalSection(heading: "第5条 (コインとアイテム)", body: "コインは、トピックやチャレンジの写真を投稿すると獲得できる、本サービス内でのみ使えるポイントです。現金その他の財産と交換することはできず、払い戻しもできません。コインで解放したアイテムは、アカウントを削除すると失われます。運営は、不正に取得されたコインやアイテムを取り消すことがあります。"),
        LegalSection(heading: "第6条 (投稿の削除・利用の制限)", body: "運営は、利用者が本規約に違反した場合や、通報を受けて必要と判断した場合、事前の通知なく投稿を削除し、またはアカウントの利用を制限・停止することがあります。"),
        LegalSection(heading: "第7条 (データの保存期間)", body: "投稿された写真の原寸画像は、投稿から30日を過ぎると自動で削除され、その後は縮小した画像のみが残ります。"),
        LegalSection(heading: "第8条 (退会)", body: "利用者は、設定の「アカウントを削除」からいつでも退会できます。削除の内容はプライバシーポリシーに定めます。"),
        LegalSection(heading: "第9条 (免責)", body: "運営は、本サービスに不具合がないこと、特定の目的に適すること、継続して提供されることを保証しません。本サービスの利用、利用者間のやりとり、データの消失によって生じた損害について、運営は故意または重大な過失がある場合を除き責任を負いません。"),
        LegalSection(heading: "第10条 (サービスの変更・終了)", body: "運営は、利用者に通知することなく、本サービスの内容を変更し、または提供を中断・終了することがあります。"),
        LegalSection(heading: "第11条 (規約の変更)", body: "運営は、必要に応じて本規約を変更できます。変更後の規約は、本サービス内に表示した時点から効力を生じます。"),
        LegalSection(heading: "第12条 (準拠法・管轄)", body: "本規約は日本法に準拠します。本サービスに関して紛争が生じた場合は、運営の所在地を管轄する裁判所を第一審の専属的合意管轄裁判所とします。"),
        LegalSection(heading: "お問い合わせ", body: "本規約に関するお問い合わせは、設定の「アプリ情報」>「お問い合わせ」からお送りください。"),
    ]

    static let privacy: [LegalSection] = [
        LegalSection(heading: "1. 基本方針", body: "topick運営 (以下「運営」) は、本サービスの利用者の個人情報を、以下の方針に従って取り扱います。"),
        LegalSection(heading: "2. 取得する情報", body: "・アカウント情報: ハンドル、表示名、パスワード (暗号化して認証サービスが保管し、運営は内容を見られません)、登録した場合の復旧用メールアドレス\n・プロフィール: アイコン画像、自己紹介、友だち、非公開設定\n・投稿: 写真、キャプション、トピック、一緒にいた人、公開範囲、投稿日時\n・やりとり: リアクション、コメント、メッセージ、友だち申請、通知\n・利用状況: コインの獲得・使用の履歴、購入したアイテム、連続投稿の記録、ブロック・ミュートの設定\n・お問い合わせ: 送信した内容とハンドル、アプリのバージョン\n本サービスは位置情報、連絡先、広告ID を取得しません。写真は撮影した画像のみを送信します。"),
        LegalSection(heading: "3. 利用目的", body: "・本サービスの提供 (投稿の表示、メッセージの送受信、友だち機能など)\n・ログインと本人確認、パスワードの再設定\n・コイン・アイテム・連続記録の管理\n・不正利用の防止と規約違反への対応\n・お問い合わせへの対応\n・本サービスの改善"),
        LegalSection(heading: "4. 公開される情報", body: "ハンドル、表示名、アイコン、自己紹介、友だちの一覧は他の利用者に表示されます (非公開アカウントの友だち一覧は友だち以外には表示されません)。投稿は選んだ公開範囲 (全体・友だちのみ など) の利用者に表示されます。"),
        LegalSection(heading: "5. 外部サービスの利用", body: "本サービスは、データの保存と認証に Google LLC が提供する Firebase (Cloud Firestore、Firebase Authentication) を利用しています。データは同社のサーバーに保存されます。"),
        LegalSection(heading: "6. 第三者への提供", body: "運営は、次の場合を除き、本人の同意なく個人情報を第三者に提供しません。\n・法令に基づく場合\n・人の生命・身体・財産の保護のために必要で、本人の同意を得ることが難しい場合"),
        LegalSection(heading: "7. 保存期間", body: "写真の原寸画像は投稿から30日後に自動で削除し、縮小画像は投稿を削除するまで保存します。その他の情報は、アカウントを削除するまで保存します。"),
        LegalSection(heading: "8. アカウントの削除", body: "設定の「アカウントを削除」から、いつでも削除できます。削除すると、プロフィール、投稿と写真、参加しているすべてのメッセージ (会話全体)、友だち・友だち申請、通知、コインの履歴を削除します。他の人の投稿に残したコメントは削除されません。削除したデータは元に戻せません。"),
        LegalSection(heading: "9. 安全管理", body: "運営は、アクセス制御のルールにより、投稿やメッセージを閲覧が許された利用者だけが読めるようにするなど、情報の漏えい・改ざんを防ぐための措置を講じます。"),
        LegalSection(heading: "10. 未成年の利用", body: "未成年の方は、保護者の同意を得たうえでご利用ください。"),
        LegalSection(heading: "11. ポリシーの変更", body: "運営は、必要に応じて本ポリシーを変更できます。変更後のポリシーは、本サービス内に表示した時点から効力を生じます。"),
        LegalSection(heading: "12. お問い合わせ", body: "個人情報の取り扱いに関するお問い合わせは、設定の「アプリ情報」>「お問い合わせ」からお送りください。"),
    ]
}

// MARK: - お問い合わせ

struct ContactView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "不具合の報告"
    @State private var text = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?

    private let kinds = ["不具合の報告", "機能の要望", "規約・プライバシー", "その他"]

    var body: some View {
        Form {
            Section {
                Picker("種類", selection: $kind) {
                    ForEach(kinds, id: \.self) { Text($0) }
                }
            }
            Section {
                TextField("内容を入力", text: $text, axis: .vertical)
                    .lineLimit(6...12)
                    .onChange(of: text) { _, new in
                        if new.count > 2000 { text = String(new.prefix(2000)) }
                    }
            } footer: {
                Text("返信が必要な場合は、復旧用メールアドレスを登録しておいてください。ハンドルと送信内容が運営に届きます。")
            }
            Section {
                Button {
                    send()
                } label: {
                    HStack {
                        Spacer()
                        if sending { ProgressView() } else { Text("送信").bold() }
                        Spacer()
                    }
                }
                .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle("お問い合わせ")
        .navigationBarTitleDisplayMode(.inline)
        .alert("送信しました", isPresented: $sent) {
            Button("OK") { dismiss() }
        } message: {
            Text("お問い合わせありがとうございます。")
        }
        .alert("送信できませんでした", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: {
            Text(error ?? "")
        }
    }

    private func send() {
        guard let uid = session.uid else { return }
        sending = true
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        Task {
            do {
                try await FS.db.collection("inquiries").addDocument(data: [
                    "uid": uid,
                    "handle": session.me?.handle ?? "",
                    "kind": kind,
                    "body": body,
                    "appVersion": version,
                    "createdAt": Timestamp(date: .now),
                ])
                Haptics.success()
                sent = true
            } catch {
                self.error = error.localizedDescription
            }
            sending = false
        }
    }
}
