下面是调整后的完整版本，可以直接覆盖 `frontend/README.md`。改了这几处：

- 目录表的 `src/config` 一行，不再说"只需配置 Core 地址"；
- 本地运行里，local-demo 注释改成"写入两个文件"；
- 环境变量第一段补回了反引号，粗体也放回了正确位置；
- 把"Core 地址不用配置"那段并进开头，去掉重复；
- 核对清单里的"三者"写明具体指什么。

（`script/local-demo.sh:3` 那行注释在另一个文件里，需要你另外改。）

````markdown
# DualPool Staking 前端

Next.js 16 (App Router) + wagmi 2 + viem + RainbowKit + TanStack Query + Tailwind 4。

## 本地运行

```bash
# 终端 1：本地链
anvil --block-time 2

# 终端 2（仓库根目录）：部署代币 + 协议 + 注资 + 经 48h 时间锁排期奖励，
# 并写入 deployments/31337.json 和 frontend/.env.local
bash script/local-demo.sh 0x你的钱包地址   # 地址可省略

# 终端 3
cd frontend
npm install
npm run gen:abi   # 合约改动后重新生成 ABI（读取 ../out）
npm run dev
```

打开 http://localhost:3000，连接钱包时选「本地开发 → Anvil 测试账户」即可免插件体验（仅本地链显示）。

## 目录

| 路径 | 作用 |
| --- | --- |
| `src/config` | 链、钱包配置；Core 地址和部署区块来自自动生成的 `deployments.generated.ts`，代币地址从链上读 |
| `src/abi` | 由 `scripts/gen-abi.mjs` 生成：Core ABI + 各模块的 error / event |
| `src/hooks/useProtocol.ts` | 3 组 multicall 读取全局 / 代币 / 用户状态，4 秒刷新 |
| `src/hooks/useTx.ts` | 发交易统一流程：模拟 → 钱包签名 → 等待上链 → 刷新数据，带 toast |
| `src/hooks/useHistory.ts` | 读取合约事件生成"我的仓位"操作记录，按区块段查询、失败自动拆分 |
| `src/hooks/useGovernance.ts` | 治理页：读取两个时间锁的提案事件（排期 / 执行 / 取消），判断状态 |
| `src/lib/proposal.ts` | 把提案 calldata 翻译成"当前值 → 新值"的中文描述 |
| `src/lib/logs.ts` | 分段读取链上日志的公共逻辑 |
| `src/hooks/useChainTime.ts` | 以区块时间校准的"链上当前时间"，倒计时不受本地链快进影响 |
| `src/lib/protocol.ts` | 前端复刻合约的奖励预估、状态判定、Pool B 提取手续费计算 |
| `src/lib/errors.ts` | 自定义 error → 中文提示 |
| `src/components` | 页面组件 |

## 配置

前端的配置分两类，来源不同：

- **Core 地址和部署区块**：只来自 `deployments/<chainId>.json`，**不用手动配置**。`npm install` / `npm run dev` / `npm run build` 前会自动执行 `scripts/sync-deployments.mjs`，从 `../deployments/` 生成 `src/config/deployments.generated.ts`。目标是测试网而清单缺失时，构建会直接失败。
- **其余配置**：来自环境变量（本地为 `.env.local`，模板见 `.env.local.example`；托管平台上在平台后台配置）。`NEXT_PUBLIC_*` 变量在**构建时**写入页面，修改后必须重新构建和发布才会生效。

| 变量 | 必填 | 取值来源 |
|---|---|---|
| `NEXT_PUBLIC_CHAIN` | 是 | `local` 或 `sepolia`，决定读取哪份清单（31337 / 11155111） |
| `NEXT_PUBLIC_RPC_URL` | 测试网必填 | 自己的 RPC 节点 |
| `NEXT_PUBLIC_LOGS_RPC_URL` | 主 RPC 是 Alchemy 免费版时必填 | 支持大范围 `eth_getLogs` 的节点 |
| `NEXT_PUBLIC_WC_PROJECT_ID` | 测试网必填 | WalletConnect projectId |
| `NEXT_PUBLIC_ENABLE_FAUCET` | 否 | 测试网填 `true` |

### 重新部署后的发布前核对

发布流程：部署脚本更新清单 → 提交清单 → 重新构建并发布前端。清单更新后，前端要重新构建才会用上新地址。发布前逐项确认清单、链上合约和前端构建指向同一次部署：

1. **清单是这次部署生成的**：确认 `deployments/<chainId>.json` 是这次部署生成的，并且已经提交。
2. **地址上确实有合约**：`cast code <core地址> --rpc-url <RPC>` 返回的不是 `0x`。
3. **重新构建**：重新执行 `npm run build`，或在托管平台上重新部署。
4. **上线后验证**：打开治理页，能看到刚用 `Propose.s.sol` 排期的提案，就说明前端和脚本连的是同一套合约。

## 页面

- `/` 质押：两个池子的质押 / 提取、实时奖励、领取与复投
- `/portfolio` 我的仓位：仓位汇总 + 全部链上操作记录
- `/governance` 治理：待生效提案（倒计时、到期后任何人可执行）、当前参数、治理结构。只读，不能直接改参数
- `/ops` 运维：只对持有 `OPERATOR_ROLE` 的钱包显示入口。奖励预算余量与续期提醒、注资（授权 + `fundRewards`）、暂停、紧急模式（需输入确认文字）

修改参数用仓库根目录的 `script/gov/Propose.s.sol`（用法见文件头注释），提案排期后会自动出现在治理页。
````

我还把小节标题"环境变量"改成了"配置"，因为这一节现在讲的两类来源里，只有一类是环境变量。如果你想保留原来的标题也可以，内容不受影响。