# toPick

全員共通のお題(トピック)が1日数題、難易度別に配られる撮影系SNS。

- iOS 26 / SwiftUI / Firebase (Auth + Firestore、Spark 無料プランで動作)
- 写真は 1080×1440 程度の JPEG に圧縮して Firestore に直接保存
- トピックは GitHub Actions の cron がプール (`scripts/topics/pool.json`) から毎日抽選して Firestore に書き込む
- 配信は SideStore (GitHub Actions で未署名 IPA をビルド)

## 構成

```
project.yml                 XcodeGen 定義 (CI で .xcodeproj を生成)
toPick/                     アプリ本体
  App/ Models/ Services/ Views/ Resources/
firebase/                   Firestore ルール・インデックス
scripts/topics/             日次トピック生成スクリプト + お題プール
.github/workflows/build.yml   IPA ビルド / タグでリリース + source.json 更新
.github/workflows/topics.yml  毎日 04:00 JST にトピックを7日先まで用意
source.json                 SideStore ソース
```

## セットアップ

### 1. Firebase

1. Firebase コンソールでプロジェクトを作成 (Spark プランのままで可)。
2. iOS アプリを追加 (バンドル ID: `com.ffuime.topick`) し、`GoogleService-Info.plist` をダウンロード。
3. **Authentication → ログイン方法** で次を有効化
   - 匿名
   - メール/パスワード → 「メールリンク (パスワードなしでログイン)」をオン
4. **Firestore Database** を作成 (ロケーションは `asia-northeast1` 推奨)。
5. ルールとインデックスをデプロイ:

```powershell
npx firebase-tools deploy --only firestore --project <プロジェクトID>
```

### 2. GitHub Secrets

リポジトリの Settings → Secrets and variables → Actions に追加:

| 名前 | 内容 |
| --- | --- |
| `GOOGLE_SERVICE_INFO_PLIST` | `GoogleService-Info.plist` を base64 にした文字列 |
| `FIREBASE_SERVICE_ACCOUNT` | Firebase → プロジェクトの設定 → サービスアカウント → 「新しい秘密鍵を生成」で得た JSON (そのまま、または base64) |

base64 の作り方 (PowerShell):

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("GoogleService-Info.plist")) | Set-Clipboard
```

### 3. 初回トピック

Actions → **Daily Topics** → Run workflow で手動実行すると、今日から7日先までのトピックが作られます。以降は毎日自動。

### 4. ビルドと配信

- `main` に push するたびに **Build IPA** が走り、Artifacts に `toPick.ipa` が上がります。
- `v1.0.0` のようなタグを push すると Release に IPA が添付され、`source.json` が自動更新されます。
- SideStore に次のソースを追加: `https://raw.githubusercontent.com/ffuime/topick/main/source.json`
  (リポジトリが public である必要があります)

## メール連携について

SideStore の無料署名では Associated Domains (ユニバーサルリンク) が使えないため、
メールのリンクをタップしてもアプリは直接開きません。
アプリの「設定 → メールアドレスを連携する」で、届いたリンクを**長押しでコピーして貼り付け**てください。

## 無料枠の目安 (Firestore Spark)

- 保存 1 GiB ≒ 投稿 2,000〜3,000 枚
- 読み取り 50,000 回/日、書き込み 20,000 回/日
