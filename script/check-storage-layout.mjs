#!/usr/bin/env node
// Storage layout guard (PRD storage rules). No jq needed.
//   Rule A: every delegatecall module (and the test harness) has EXACTLY the Core layout.
//           Any linear state var declared outside DualPoolBase breaks this; ERC-7201
//           namespaced storage does not appear in the layout and is therefore allowed.
//   Rule B: the Core layout equals the frozen snapshot in snapshots/.
// Usage: node script/check-storage-layout.mjs            (check)
//        node script/check-storage-layout.mjs --update   (rewrite snapshots after an intended change)
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";

const CORE = "DualPoolStaking";
const MUST_MATCH_CORE = ["DualPoolAdminModule", "DualPoolUserModule", "EngineHarness"];
const SNAPSHOT_DIR = "snapshots";
const update = process.argv.includes("--update");

const inspect = (c) =>
  JSON.parse(execFileSync("forge", ["inspect", c, "storage-layout", "--json"], { encoding: "utf8" }));

const fmt = (rows) => rows.map((r) => `${r.slot}:${r.offset} ${r.label} ${r.type}`).join("\n");

// Drop AST ids so the comparison is stable across compilations.
const stripId = (type) => type.replace(/\)\d+/g, ")");

// 槽位相加：顶层是十进制数字；mapping / 动态数组的元素位于 keccak 派生槽，用 "h" 表示相对位置。
const addSlot = (base, rel) => (/^\d+$/.test(base) ? (BigInt(base) + BigInt(rel)).toString() : `${base}+${rel}`);

// 展开为逐成员的行：结构体成员、mapping 值、数组元素都递归比较名称、槽位、偏移和类型，
// 这样只调换结构体内部成员顺序（类型名和顶层位置不变）也会被发现。
const normalize = (layout) => {
  const rows = [];
  const walk = (label, slot, offset, typeId) => {
    rows.push({ label, slot, offset, type: stripId(typeId) });
    const t = layout.types?.[typeId];
    if (!t) return;
    if (t.members) {
      for (const m of t.members) walk(`${label}.${m.label}`, addSlot(slot, m.slot), m.offset, m.type);
    } else if (t.value) {
      walk(`${label}[key]`, "h", 0, t.value); // mapping 值
    } else if (t.base) {
      walk(`${label}[i]`, t.encoding === "inplace" ? slot : "h", 0, t.base); // 数组元素
    }
  };
  for (const { label, slot, offset, type } of layout.storage) walk(label, String(slot), offset, type);
  return rows;
};

// 自检：在内存里把快照中 PoolInfo 的前两个成员换序，比较必须能发现差异，否则说明检查本身失效。
{
  const snap = JSON.parse(readFileSync(`${SNAPSHOT_DIR}/DualPoolStaking.json`, "utf8"));
  const mutated = structuredClone(snap);
  const poolId = Object.keys(mutated.types).find((k) => k.startsWith("t_struct(PoolInfo)"));
  const [m0, m1] = mutated.types[poolId].members;
  [m0.slot, m1.slot] = [m1.slot, m0.slot];
  if (fmt(normalize(snap)) === fmt(normalize(mutated))) {
    console.error("❌ self-test: swapping PoolInfo members was NOT detected; the layout check is broken");
    process.exit(1);
  }
}

function diff(name, expected, actual) {
  const a = fmt(expected).split("\n"), b = fmt(actual).split("\n");
  const removed = a.filter((x) => !b.includes(x)), added = b.filter((x) => !a.includes(x));
  console.error(`❌ ${name}`);
  removed.forEach((x) => console.error(`   - ${x}`));
  added.forEach((x) => console.error(`   + ${x}`));
  if (!removed.length && !added.length) console.error("   (same entries, different order)");
}

execFileSync("forge", ["build"], { stdio: "ignore" });

const raw = Object.fromEntries([CORE, ...MUST_MATCH_CORE].map((c) => [c, inspect(c)]));
const core = normalize(raw[CORE]);
let failed = false;

for (const c of MUST_MATCH_CORE) {
  const l = normalize(raw[c]);
  if (fmt(l) !== fmt(core)) {
    failed = true;
    diff(`Rule A: ${c} layout differs from ${CORE} (declare shared state only in DualPoolBase; module-private state must use ERC-7201)`, core, l);
  }
}

for (const c of [CORE, ...MUST_MATCH_CORE]) {
  const path = `${SNAPSHOT_DIR}/${c}.json`;
  if (update) {
    writeFileSync(path, JSON.stringify(raw[c], null, 2) + "\n");
    continue;
  }
  const snap = normalize(JSON.parse(readFileSync(path, "utf8")));
  if (fmt(snap) !== fmt(normalize(raw[c]))) {
    failed = true;
    diff(`Rule B: ${c} layout differs from ${path} (run with --update only if the change is intended and pre-deployment)`, snap, normalize(raw[c]));
  }
}

if (failed) process.exit(1);
console.log(update ? "✅ snapshots updated" : "✅ storage layout OK (modules == core, core == snapshot)");
