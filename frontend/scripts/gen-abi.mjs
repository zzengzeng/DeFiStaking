// 从 Foundry 编译产物生成前端 ABI：Core 的函数 + 两个模块/引擎里定义的错误和事件。
// Core 通过 delegatecall 执行模块代码，模块里的 revert 也会从 Core 地址抛出，
// 所以前端必须知道模块的错误定义，才能把报错解码成可读的名字。
// 用法：在仓库根目录先 forge build，然后 cd frontend && npm run gen:abi
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

const out = resolve(import.meta.dirname, "../../out");
const load = (file, name) => JSON.parse(readFileSync(`${out}/${file}/${name}.json`, "utf8")).abi;

const core = load("DualPoolStaking.sol", "DualPoolStaking");
const extras = [
  ...load("DualPoolUserModule.sol", "DualPoolUserModule"),
  ...load("DualPoolAdminModule.sol", "DualPoolAdminModule"),
  ...load("DualPoolStakingAdmin.sol", "DualPoolStakingAdmin"),
].filter((x) => x.type === "error" || x.type === "event");

const key = (x) => `${x.type}:${x.name}(${(x.inputs ?? []).map((i) => i.type).join(",")})`;
const seen = new Set(core.map(key));
const merged = [...core];
for (const x of extras) if (!seen.has(key(x))) (seen.add(key(x)), merged.push(x));

writeFileSync(
  resolve(import.meta.dirname, "../src/abi/dualPool.ts"),
  `// 自动生成，请勿手改：npm run gen:abi\nexport const dualPoolAbi = ${JSON.stringify(merged, null, 2)} as const;\n`,
);
console.log(`dualPoolAbi: ${merged.length} entries`);
