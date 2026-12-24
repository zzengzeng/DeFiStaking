// 把仓库根目录 deployments/*.json 同步成前端模块：前端的 Core 地址和部署区块只从这里来。
// npm run dev / npm run build 之前自动执行（predev / prebuild），不需要手动运行。
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { parseEnv } from "node:util";

const dir = resolve(import.meta.dirname, "../../deployments");
const out = resolve(import.meta.dirname, "../src/config/deployments.generated.ts");
const isAddr = (a) => typeof a === "string" && /^0x[0-9a-fA-F]{40}$/.test(a);

const all = {};
if (existsSync(dir)) {
  for (const f of readdirSync(dir).filter((f) => /^\d+\.json$/.test(f))) {
    const d = JSON.parse(readFileSync(resolve(dir, f), "utf8"));
    const id = Number(f.slice(0, -5));
    if (d.chainId !== id) throw new Error(`${f}: chainId ${d.chainId} 与文件名不一致`);
    if (!isAddr(d.core)) throw new Error(`${f}: core 地址无效`);
    if (!Number.isInteger(d.startBlock) || d.startBlock < 0) throw new Error(`${f}: startBlock 无效`);
    all[id] = { core: d.core, startBlock: d.startBlock };
  }
}

// 目标链：托管平台上来自环境变量，本地来自 .env.local（这个脚本不经过 Next，需要自己读）
const envFile = resolve(import.meta.dirname, "../.env.local");
const fileEnv = existsSync(envFile) ? parseEnv(readFileSync(envFile, "utf8")) : {};
const env = (k) => process.env[k] ?? fileEnv[k];
const chain = env("NEXT_PUBLIC_CHAIN") ?? "local";
const chainId = { local: 31337, sepolia: 11155111 }[chain];
if (!chainId) throw new Error(`未知的 NEXT_PUBLIC_CHAIN: ${chain}`);
if (!all[chainId]) {
  const msg = `缺少 deployments/${chainId}.json（NEXT_PUBLIC_CHAIN=${chain}）`;
  if (chain !== "local") throw new Error(`${msg}，停止构建`);
  console.warn(`⚠ ${msg}：本地请先运行 bash script/local-demo.sh`);
}
for (const k of ["NEXT_PUBLIC_CORE_ADDRESS", "NEXT_PUBLIC_START_BLOCK"]) {
  if (env(k)) console.warn(`⚠ ${k} 已不再使用（改为读取 deployments/${chainId}.json），可以删掉`);
}

writeFileSync(
  out,
  `// 自动生成，请勿手改：npm run sync:deployments（来源：deployments/*.json）\n` +
    `export const deployments: Record<number, { core: \`0x\${string}\`; startBlock: number }> = ` +
    `${JSON.stringify(all, null, 2)};\n`,
);
console.log(`deployments 已同步: ${Object.keys(all).join(", ") || "（无）"}，目标链 ${chainId}`);