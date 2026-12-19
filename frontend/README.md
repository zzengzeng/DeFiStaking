# DualPool Staking 前端

Next.js 16 (App Router) + wagmi 2 + viem + RainbowKit + TanStack Query + Tailwind 4。

## 本地运行

```bash
# 终端 1：本地链
anvil --block-time 2

# 终端 2（仓库根目录）：部署代币 + 协议 + 注资 + 经 48h 时间锁排期奖励，并写入 frontend/.env.local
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
| `src/config` | 链、钱包、合约地址（只需配置 Core 地址，代币地址从链上读） |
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

## 环境变量

见 `.env.local.example`。部署到测试网时设置 `NEXT_PUBLIC_CHAIN=sepolia`、RPC、Core 地址、`NEXT_PUBLIC_START_BLOCK`（取 `deployments/11155111.json` 里的 startBlock）、`NEXT_PUBLIC_LOGS_RPC_URL`（主 RPC 若是 Alchemy 免费版则必填）和 WalletConnect projectId。

## 页面

- `/` 质押：两个池子的质押 / 提取、实时奖励、领取与复投
- `/portfolio` 我的仓位：仓位汇总 + 全部链上操作记录
- `/governance` 治理：待生效提案（倒计时、到期后任何人可执行）、当前参数、治理结构。只读，不能直接改参数
- `/ops` 运维：只对持有 `OPERATOR_ROLE` 的钱包显示入口。奖励预算余量与续期提醒、注资（授权 + `fundRewards`）、暂停、紧急模式（需输入确认文字）

修改参数用仓库根目录的 `script/gov/Propose.s.sol`（用法见文件头注释），提案排期后会自动出现在治理页。
