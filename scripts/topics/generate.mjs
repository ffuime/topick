// 毎日のトピックを Firestore に書き込む (GitHub Actions から実行)
// - 1日の区切りは JST 5:00
// - かんたん/ふつう/むずかしい 各1題 + +α(高難易度) 3題
// - 今日から DAYS_AHEAD 日先までを用意し、既にある日は上書きしない
// - プールを固定シードでシャッフルし、日数で順番に引くので、一巡するまで重複しない

import { readFileSync } from "node:fs";
import { initializeApp, cert } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";

const DAYS_AHEAD = Number(process.env.DAYS_AHEAD ?? 7);
const FORCE = process.env.FORCE === "true";

const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
if (!raw) {
  console.error("FIREBASE_SERVICE_ACCOUNT が設定されていません");
  process.exit(1);
}
const credentials = JSON.parse(raw.trim().startsWith("{") ? raw : Buffer.from(raw, "base64").toString("utf8"));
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
