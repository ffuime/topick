// 毎日のトピックを Firestore に書き込む (GitHub Actions から実行)
// - 1日の区切りは JST 5:00
// - かんたん/ふつう/むずかしい 各1題 + +α(高難易度) 3題
// - 今日から DAYS_AHEAD 日先までを用意し、既にある日は上書きしない
// - プールを固定シードでシャッフルし、日数で順番に引くので、一巡するまで重複しない

import { readFileSync } from "node:fs";
import { initializeApp, cert } from "firebase-admin/app";
import { getFirestore, FieldValue } from "firebase-admin/firestore";
import sharp from "sharp";

const DAYS_AHEAD = Number(process.env.DAYS_AHEAD ?? 7);
const FORCE = process.env.FORCE === "true";
// 原寸画像を残す日数 (それより古い投稿は一覧用の縮小画像だけ残す)
const KEEP_FULL_DAYS = Number(process.env.KEEP_FULL_DAYS ?? 30);

// 失敗理由を GitHub Actions の注釈 (Summary 画面に表示される) として出す
function fail(message) {
  console.log(`::error title=Daily Topics::${String(message).replace(/\r?\n/g, " ").slice(0, 900)}`);
  process.exit(1);
}
process.on("unhandledRejection", (e) => fail(e?.stack ?? e?.message ?? e));
process.on("uncaughtException", (e) => fail(e?.stack ?? e?.message ?? e));

const raw = (process.env.FIREBASE_SERVICE_ACCOUNT ?? "").trim();
if (!raw) fail("Secret FIREBASE_SERVICE_ACCOUNT が空です。リポジトリの Settings → Secrets and variables → Actions に登録してください。");
let credentials;
try {
  credentials = JSON.parse(raw.startsWith("{") ? raw : Buffer.from(raw, "base64").toString("utf8"));
} catch (e) {
  fail(`FIREBASE_SERVICE_ACCOUNT を JSON として読めません (先頭: ${raw.slice(0, 12)}…)。サービスアカウントの JSON ファイルの中身を丸ごと貼り付けてください。 ${e.message}`);
}
if (credentials.type !== "service_account" || !credentials.private_key || !credentials.project_id) {
  fail(`FIREBASE_SERVICE_ACCOUNT がサービスアカウント鍵ではありません (type=${credentials.type}, keys=${Object.keys(credentials).join(",")})。GoogleService-Info.plist ではなく「プロジェクトの設定 → サービスアカウント → 新しい秘密鍵を生成」の JSON を使ってください。`);
}
const who = `project_id=${credentials.project_id}, client_email=${credentials.client_email}`;
console.log(`::notice title=Service account::${who}`);
initializeApp({ credential: cert(credentials) });
const db = getFirestore();

const pool = JSON.parse(readFileSync(new URL("./pool.json", import.meta.url), "utf8"));

function mulberry32(seed) {
  return function () {
    let t = (seed += 0x6d2b79f5);
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function shuffled(list, seed) {
  const rand = mulberry32(seed);
  const a = [...list];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rand() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

// 周回ごとに並び順を変える
function pick(list, index, salt) {
  const round = Math.floor(index / list.length);
  const order = shuffled(list, 1000 * salt + round);
  return order[index % list.length];
}

function topicDate(offsetDays) {
  const now = Date.now() + 9 * 3600 * 1000 - 5 * 3600 * 1000 + offsetDays * 86400 * 1000;
  return new Date(now).toISOString().slice(0, 10);
}

function dayNumber(date) {
  return Math.floor(Date.parse(date + "T00:00:00Z") / 86400000);
}

function build(date) {
  const n = dayNumber(date);
  const t = (item, difficulty, suffix) => ({
    id: `${date}-${suffix}`,
    title: item.title,
    difficulty,
    hint: item.hint ?? "",
  });
  return {
    date,
    topics: [
      t(pick(pool.easy, n, 1), 1, "e"),
      t(pick(pool.normal, n, 2), 2, "n"),
      t(pick(pool.hard, n, 3), 3, "h"),
    ],
    extra: [0, 1, 2].map((k) => t(pick(pool.extreme, n * 3 + k, 4), 4, `x${k + 1}`)),
  };
}

// ---- 週間・月間チャレンジ ----
function isoWeek(dateStr) {
  const d = new Date(dateStr + "T00:00:00Z");
  const day = (d.getUTCDay() + 6) % 7; // 月曜 = 0
  d.setUTCDate(d.getUTCDate() - day + 3); // その週の木曜
  const year = d.getUTCFullYear();
  const jan4 = new Date(Date.UTC(year, 0, 4));
  const week = 1 + Math.round(((d - jan4) / 86400000 - 3 + ((jan4.getUTCDay() + 6) % 7)) / 7);
  return { year, week };
}

function weekRange(dateStr) {
  const d = new Date(dateStr + "T00:00:00Z");
  const day = (d.getUTCDay() + 6) % 7;
  const start = new Date(d.getTime() - day * 86400000);
  const end = new Date(start.getTime() + 6 * 86400000);
  return [start.toISOString().slice(0, 10), end.toISOString().slice(0, 10)];
}

function monthRange(dateStr) {
  const [y, m] = dateStr.split("-").map(Number);
  const start = `${y}-${String(m).padStart(2, "0")}-01`;
  const end = new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
  return [start, end];
}

async function ensureChallenge(id, kind, index, range, salt) {
  const ref = db.collection("challenges").doc(id);
  const snap = await ref.get();
  if (snap.exists && !FORCE) return;
  const item = pick(pool.challenge, index, salt);
  await ref.set({ id, kind, title: item.title, hint: item.hint ?? "", startDate: range[0], endDate: range[1] });
  console.log(`${id}: ${item.title}`);
}

async function ensureChallenges() {
  for (const offset of [0, 7]) {
    const date = topicDate(offset);
    const { year, week } = isoWeek(date);
    const id = `w-${year}-${String(week).padStart(2, "0")}`;
    await ensureChallenge(id, "week", year * 53 + week, weekRange(date), 5);
  }
  for (const offset of [0, 31]) {
    const date = topicDate(offset);
    const [y, m] = date.split("-").map(Number);
    const id = `m-${y}-${String(m).padStart(2, "0")}`;
    await ensureChallenge(id, "month", y * 12 + m, monthRange(date), 6);
  }
}

// ---- 古い投稿に公開範囲を付ける (公開範囲の導入前の投稿は「公開」扱い) ----
async function migratePosts() {
  const snap = await db.collection("posts").select("authorId", "visibility").get();
  let n = 0;
  for (const doc of snap.docs) {
    const data = doc.data();
    if (data.visibility) continue;
    await doc.ref.update({ visibility: "public", allowedIds: [data.authorId] });
    n++;
  }
  if (n) console.log(`migrated ${n} posts`);
}

// 一覧用の縮小画像 (1440px, 250KB 以下)
async function makePreview(buffer) {
  for (const side of [1440, 1200, 1080, 900]) {
    for (let q = 80; q >= 40; q -= 8) {
      const out = await sharp(buffer).rotate().resize(side, side, { fit: "inside", withoutEnlargement: true }).jpeg({ quality: q, mozjpeg: true }).toBuffer();
      if (out.length <= 250_000) return out;
    }
  }
  throw new Error("preview too large");
}

// 原寸画像が投稿ドキュメントに入っている古い投稿を、縮小画像 + postImages に分ける
async function splitImages() {
  let n = 0;
  for (;;) {
    // image フィールドを持つ投稿だけが並ぶ
    const snap = await db.collection("posts").orderBy("image").limit(20).get();
    if (snap.empty) break;
    for (const doc of snap.docs) {
      const data = doc.data();
      const buffer = Buffer.from(data.image);
      const preview = await makePreview(buffer);
      const batch = db.batch();
      batch.set(db.collection("postImages").doc(doc.id), {
        authorId: data.authorId,
        image: buffer,
        date: data.date,
        createdAt: data.createdAt,
      });
      batch.update(doc.ref, { thumb: preview, image: FieldValue.delete() });
      await batch.commit();
      n++;
    }
  }
  if (n) console.log(`split images of ${n} posts`);
}

// 古い投稿の原寸画像を消す
async function trimFullImages() {
  const cutoff = topicDate(-KEEP_FULL_DAYS);
  let n = 0;
  for (;;) {
    const snap = await db.collection("postImages").where("date", "<", cutoff).select().limit(300).get();
    if (snap.empty) break;
    const batch = db.batch();
    snap.docs.forEach((d) => batch.delete(d.ref));
    await batch.commit();
    n += snap.size;
  }
  if (n) console.log(`deleted ${n} full images older than ${cutoff}`);
}

try {
  await ensureChallenges();
  await migratePosts();
  await splitImages();
  await trimFullImages();
  for (let d = 0; d <= DAYS_AHEAD; d++) {
    const date = topicDate(d);
    const ref = db.collection("topics").doc(date);
    const snap = await ref.get();
    if (snap.exists && !FORCE) {
      console.log(`${date}: 既存のためスキップ`);
      continue;
    }
    const doc = build(date);
    await ref.set(doc);
    console.log(`${date}: ${doc.topics.map((x) => x.title).join(" / ")} | +α ${doc.extra.map((x) => x.title).join(" / ")}`);
  }
} catch (e) {
  fail(`Firestore への書き込みに失敗しました (${who}): ${e.code ?? ""} ${e.message}`);
}
