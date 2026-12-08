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

// Drop AST ids so the comparison is stable across compilations.
const normalize = (layout) =>
  layout.storage.map(({ label, slot, offset, type }) => ({ label, slot, offset, type: type.replace(/\)\d+/g, ")") }));

const fmt = (rows) => rows.map((r) => `${r.slot}:${r.offset} ${r.label} ${r.type}`).join("\n");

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
