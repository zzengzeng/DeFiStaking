# DualPool Staking

双池质押协议：质押 TokenA 或 TokenB，赚取 TokenB 奖励。参数修改全部经过链上时间锁，任何状态下都保留本金退出通道。

**在线体验（Sepolia）：<https://defi-staking-zeta.vercel.app>**
· 需求规格：[PRD.md](PRD.md)
· 前端说明：[frontend/README.md](frontend/README.md)

> ⚠️ 本项目仅部署在测试网，**未经外部审计**，请勿用于真实资产。

---

## 功能概览

| | Pool A | Pool B |
| --- | --- | --- |
| 质押 | TokenA | TokenB |
| 奖励 | TokenB | TokenB |
| 锁仓 | 无，随时提取、无手续费 | 锁仓期内提前退出收罚金；到期后按持有时长阶梯收费，长期持有免费 |
| 复投 | 两个池子的奖励可一键转为 Pool B 本金（`compoundB`） | |

- **奖励按时间线性发放**：运维地址注入预算，治理排期一个周期，`速率 = 预算 ÷ 时长`，按质押份额实时分配。没人质押的时段不发放，预算留到下一期。
- **WADP 防套利**：追加质押时按时间加权平均重算持有起点，无法通过追加 1 wei 来重置费率阶梯。
- **资金安全不变量**：
  - **健康状态（无坏账）**：合约实际持有的 TokenB 足额覆盖本金、待付奖励、预算和手续费，账面上的每一笔都有真钱对应。
  - **出现坏账后**：奖励预算不足时，用户已赚取的奖励照常记账，缺口记为坏账（bad debt）。此时账目只在"实际余额 + 已记坏账"口径下对齐，**坏账不是现金，不能被领取**。本金始终按实际余额保护、不受坏账影响；奖励只能按实际余额扣除本金、手续费和预算后的部分兑付（`forceClaimAll`，先到先得），未兑付部分保留为用户债权，待治理通过 `resolveBadDebt` 补款后再领。
- **兼容非标准代币**：支持转账收税（fee-on-transfer）和不返回 bool 的 ERC20，按实际到账金额记账。
- **退出权最终可达**：暂停超过 72 小时后用户可以免费取回本金；紧急模式和停机状态下，只要合约余额足以覆盖本金，本金就始终可以取回，不会因为奖励账目有缺口而被卡住（由退出能力不变量持续验证）；且越往后的状态对用户越宽松。

## 架构

```mermaid
flowchart LR
    User((用户)) -->|stake / withdraw / claim / compound| Core
    Operator((运维多签)) -->|pause / enableEmergencyMode / fundRewards<br/>立即生效| Core

    GovMultisig((治理多签)) -->|schedule / execute| TG[TimelockGovernance<br/>48h]
    SuperMultisig((超级多签)) -->|schedule / execute| TS[TimelockSuper<br/>72h]
    TG -->|参数 · 奖励排期 · 解除暂停| Facade[DualPoolStakingAdmin<br/>治理门面]
    TS -->|模块升级 · 角色变更| Facade
    Facade -->|ADMIN_ROLE / DEFAULT_ADMIN_ROLE| Core

    Core[DualPoolStaking<br/>Core：存储 · 路由 · 角色] -.->|delegatecall| UM[DualPoolUserModule<br/>用户操作]
    Core -.->|delegatecall| AM[DualPoolAdminModule<br/>治理操作]
```

| 合约 | 职责 |
| --- | --- |
| `DualPoolStaking`（Core） | 唯一的存储和资金持有者；角色管理、入口路由，把具体逻辑 `delegatecall` 给两个模块 |
| `DualPoolUserModule` | 质押、提取、领取、复投、紧急提取 |
| `DualPoolAdminModule` | 奖励排期、参数设置、停机清算、坏账处理等治理逻辑 |
| `DualPoolStakingAdmin` | 治理门面：只接受两个时间锁的调用，按 48h / 72h 两档分别鉴权，不持有资金、没有通用 call |
| `TimelockController` ×2 | OpenZeppelin 标准时间锁，self-administered（无外部管理员），任何人可在到期后执行 |

Core 不可升级；模块可以通过 72 小时超级时间锁替换。为防止 `delegatecall` 写坏存储，所有线性状态只能声明在 `DualPoolBase` 中，CI 会检查模块与 Core 的存储布局逐槽一致，并与 `snapshots/` 中的快照对比（见 [PRD §1.5](PRD.md)）。

## 角色与权限

| 角色 | 持有者 | 能做什么 | 延迟 |
| --- | --- | --- | --- |
| 用户 | 任何地址 | 质押、提取、领取、复投、紧急提取 | — |
| Operator | 运维多签 | 暂停、开启紧急模式、注入奖励预算 | 立即 |
| Admin | 治理门面 ← 48h 时间锁 | 奖励排期 / 取消、费率、锁仓期、上限等参数、解除暂停、提取手续费 | 48 小时 |
| Super Admin | 治理门面 ← 72h 时间锁 | 替换模块、更换 Admin / Operator | 72 小时 |

阻断性操作（暂停、紧急模式）立即生效，便于出事时快速止损；所有会影响用户收益或资金的操作都要公示，用户有时间在生效前撤出。部署脚本会断言部署者最终不持有任何角色。

## 协议状态

```mermaid
stateDiagram-v2
    [*] --> Normal
    Normal --> Paused: Operator 暂停
    Paused --> Normal: 治理解除暂停（48h）
    Paused --> PauseExpired: 超过 72 小时
    Normal --> Emergency: Operator 开启紧急模式
    Paused --> Emergency
    Emergency --> Shutdown: 治理激活 / 7 天后任何人可推进
```

| 状态 | 用户能做什么 |
| --- | --- |
| Normal | 全部功能 |
| Paused | 暂停存取和领奖，奖励停止累积；超过 72 小时后可免费取回本金 |
| Emergency | 奖励冻结，可免罚金取回本金（不可逆） |
| Shutdown | Pool B 视为全部解锁，不收任何费用，可领取已确权的奖励 |

## Sepolia 部署

| 合约 | 地址 |
| --- | --- |
| DualPoolStaking（Core） | [`0xb558C117E32d83061DB69B14fb02b87C2466b41f`](https://sepolia.etherscan.io/address/0xb558C117E32d83061DB69B14fb02b87C2466b41f) |
| DualPoolStakingAdmin（Facade） | [`0x3A8fcC6539b0ee519054D26eA41A1209F90Dc65d`](https://sepolia.etherscan.io/address/0x3A8fcC6539b0ee519054D26eA41A1209F90Dc65d) |
| DualPoolUserModule | [`0x92C05E554914d8DCAdCF7754c5e597D2aF968355`](https://sepolia.etherscan.io/address/0x92C05E554914d8DCAdCF7754c5e597D2aF968355) |
| DualPoolAdminModule | [`0x75B4446B91ab8bE1A7753dd96c7Af95A3EfaFD76`](https://sepolia.etherscan.io/address/0x75B4446B91ab8bE1A7753dd96c7Af95A3EfaFD76) |
| TimelockGovernance（48h） | [`0xb7EC2f75945faD35c5a72923621849FC461A3D09`](https://sepolia.etherscan.io/address/0xb7EC2f75945faD35c5a72923621849FC461A3D09) |
| TimelockSuper（72h） | [`0xa4E1B0d8871D8F6F466691ea96076F0fe4202906`](https://sepolia.etherscan.io/address/0xa4E1B0d8871D8F6F466691ea96076F0fe4202906) |
| TokenA（ZZTKA，测试币） | [`0xbd1ea15E7F4774Df55b99d4Bae731dD0B4E602DE`](https://sepolia.etherscan.io/address/0xbd1ea15E7F4774Df55b99d4Bae731dD0B4E602DE) |
| TokenB（ZZTKB，测试币） | [`0x65E926f4B96D9f29082Fc6B3758132EcCC73bbf1`](https://sepolia.etherscan.io/address/0x65E926f4B96D9f29082Fc6B3758132EcCC73bbf1) |

全部合约已在 Etherscan 验证源码。地址和部署区块记录在 [`deployments/11155111.json`](deployments/11155111.json)，由部署脚本自动写入，是唯一来源：治理脚本 `script/gov/Propose.s.sol` 运行时读取它；前端在 `npm run dev` / `npm run build` 前由 `frontend/scripts/sync-deployments.mjs` 自动同步，不需要手动配置地址。重新部署后，重新构建并发布前端即可。

## 仓库结构

```
src/
  core/            Core、两个模块、奖励引擎、存储布局与角色
  governance/      治理门面 DualPoolStakingAdmin
  interfaces/
test/              单元测试、审计回归、不变量测试（Normal / Shutdown / ShutdownExit 三套 handler）
script/
  DeployDualPool.s.sol     部署时间锁 + 模块 + Core + 门面，完成角色交接并逐项断言
  gov/Propose.s.sol        通用治理提案：schedule / execute / cancel / status；MODE=resolveBadDebt 为补坏账批量提案
  local-demo.sh            本地 anvil 一键部署演示环境
  demo-bad-debt.sh         本地 anvil 补坏账演示：造坏账 → 时间锁批量提案 → 执行 → 核对
  check-storage-layout.*   存储布局检查（CI 使用）
deployments/       各链部署地址
snapshots/         存储布局快照
frontend/          Next.js 前端
PRD.md             需求规格说明书
```

## 快速开始

依赖：[Foundry](https://getfoundry.sh)（CI 固定 v1.10.1）、Node.js 22。

```bash
git clone --recursive https://github.com/zzengzeng/DeFiStaking.git
cd DeFiStaking
forge build
forge test
```

### 本地完整演示

```bash
# 终端 1：本地链
anvil --block-time 2

# 终端 2：部署测试币 + 协议，注资并经时间锁排期奖励，写入 frontend/.env.local
bash script/local-demo.sh

# 终端 3：前端
cd frontend && npm install && npm run dev
```

可选：在终端 2 继续运行 `bash script/demo-bad-debt.sh [A|B] [金额 TKB]`，演示补坏账全流程。坏账在正常流程中不可达（PRD 决策 L-4），脚本用 `anvil_setStorageAt` 把池子的 `badDebt` 和 `totalPending` 同时加上该金额来模拟，再经治理时间锁补上并核对余额。造出的 pending 没有对应用户，演示完请重启 anvil。

打开 <http://localhost:3000>，连接钱包时选「Anvil 测试账户」即可免插件体验。

## 部署到测试网

在仓库根目录的 `.env` 里配置：

| 变量 | 说明 |
| --- | --- |
| `PRIVATE_KEY` | 部署钱包（部署完成后不持有任何角色） |
| `TOKEN_A` / `TOKEN_B` | 质押币和奖励币地址 |
| `TIMELOCK_GOV_PROPOSER` / `TIMELOCK_SUPER_PROPOSER` | 两个时间锁的提案人，必须不同；主网必须是多签合约 |
| `OPERATOR` | 运维地址，不能与提案人、部署者相同；主网必须是多签合约 |
| `TREASURY` | 手续费接收地址 |
| `REWARD_RATE_CAP_SUPPLY` | 用于计算奖励速率上限的供应量 |
| `MAX_TVL_CAP_A` / `MAX_TVL_CAP_B`、`MIN_STAKE_A` / `MIN_STAKE_B`、`MIN_CLAIM` | 初始参数 |
| `UNPAUSE_COOLDOWN` | 可选，暂停后最早多久能解除，默认 24 小时 |

```bash
source .env
forge script script/DeployDualPool.s.sol:DeployDualPool \
  --rpc-url $SEPOLIA_RPC_URL --broadcast --slow --verify
```

脚本结束时写出 `deployments/<chainId>.json`。

## 运营与治理

**注入奖励**（运维地址，立即生效）：用前端的「运维」页（只对运维地址显示），或：

```bash
cast send $TOKEN_B "approve(address,uint256)" $CORE 3000ether --private-key $OPERATOR_PRIVATE_KEY --rpc-url $SEPOLIA_RPC_URL
cast send $CORE "fundRewards(uint8,uint256)" 0 3000ether --private-key $OPERATOR_PRIVATE_KEY --rpc-url $SEPOLIA_RPC_URL
```

**治理提案**（`script/gov/Propose.s.sol`）：把对门面的调用用 `cast calldata` 编码后交给脚本。脚本会先模拟执行，预检失败时拒绝排期。

```bash
# 排期：Pool A 开始一期 30 天的奖励
CALLDATA=$(cast calldata "scheduleRewards(uint8,uint256)" 0 2592000) \
  forge script script/gov/Propose.s.sol --rpc-url $SEPOLIA_RPC_URL --private-key $GOV_PROPOSER_PRIVATE_KEY --broadcast

# 查看状态 / 48 小时后执行（执行人不限）
CALLDATA=... ACTION=status  forge script script/gov/Propose.s.sol --rpc-url $SEPOLIA_RPC_URL
CALLDATA=... ACTION=execute forge script script/gov/Propose.s.sol --rpc-url $SEPOLIA_RPC_URL --private-key <任意有 ETH 的私钥> --broadcast
```

**补坏账**要时间锁连发两笔：先 `tokenB.approve(core, 金额)`，再门面 `resolveBadDebt(金额)`（付款人固定是治理时间锁，Core 从它账上划走 TokenB）。用 `MODE=resolveBadDebt`，脚本会自己拼出这两笔，走 `scheduleBatch` / `executeBatch`：

```bash
# 1. 先给治理时间锁转够 TokenB（谁转都可以）
cast send $TOKEN_B "transfer(address,uint256)" $TIMELOCK_GOV 10ether --private-key <持币地址私钥> --rpc-url $SEPOLIA_RPC_URL

# 2. 排期（预检会检查时间锁余额，并按顺序模拟两笔调用）
MODE=resolveBadDebt AMOUNT=10000000000000000000 \
  forge script script/gov/Propose.s.sol --rpc-url $SEPOLIA_RPC_URL --private-key $GOV_PROPOSER_PRIVATE_KEY --broadcast

# 3. 48 小时后执行：MODE / AMOUNT / SALT 必须与排期时完全一致，否则算出的提案 id 对不上
MODE=resolveBadDebt AMOUNT=10000000000000000000 ACTION=execute \
  forge script script/gov/Propose.s.sol --rpc-url $SEPOLIA_RPC_URL --private-key <任意有 ETH 的私钥> --broadcast
```

模块升级、更换角色用 `TIMELOCK=super`（72 小时）。排期后的提案会出现在前端「治理」页，显示参数变化和倒计时，到期后任何人都可以点"执行"。

## 前端

Next.js 16 + wagmi 2 + viem + RainbowKit + Tailwind 4，直接读链，不依赖后端或索引服务。

| 页面 | 内容 |
| --- | --- |
| `/` 质押 | 两个池子的质押 / 提取、实时奖励、领取与复投、协议状态 |
| `/portfolio` 我的仓位 | 仓位汇总、全部链上操作记录 |
| `/governance` 治理 | 时间锁上的提案（中文翻译出"当前值 → 新值"）、当前参数、治理结构 |
| `/ops` 运维 | 仅运维地址可见：预算余量与续期提醒、注资、暂停、紧急模式 |

发交易前都会先模拟，合约会 revert 时直接显示中文原因，不浪费 gas。详见 [frontend/README.md](frontend/README.md)。

## 测试与 CI

26 个测试套件、585 个测试全部通过（`forge test`）。

- 单元测试按功能拆分：质押、提取、领取、复投、奖励排期、暂停恢复、角色、治理门面、停机清算、坏账修复、代币回收等；
- 审计回归测试（`AuditRegression.t.sol`）：针对历次审计发现的问题逐条复现；
- 不变量测试：Normal 和 Shutdown 两套 handler（各 256 轮 × 32 步），外加一套深度不变量测试（2000 轮、30 万次调用），在随机操作序列下检查资金覆盖、账本对账等不变量；
- 退出能力不变量（`InvariantShutdownExit.t.sol`）：handler 会主动扣掉合约里本金以外的 B 币，制造“本金足额、奖励账目有缺口”的局面。规则是：停机后、finalize 前，只要余额 ≥ B 池总本金，任何持仓用户取出全部本金都必须成功（每次检查前存档、检查后读档，不影响后续随机操作）。在 T4/T5 修复前的代码上，3 步即可复现“本金够却退不出”；修复后 8192 次调用全部通过。
- 非标准代币：fee-on-transfer、转账时增发、不返回 bool 的 ERC20；
- 部署脚本测试：模拟完整部署和角色交接。

CI（GitHub Actions）每次推送都会执行：`forge fmt --check` → 存储布局检查 → `forge test`。

## 安全说明

- 未经外部审计，仅用于学习和测试网演示；
- Super Admin（72h 时间锁）可以替换模块，相当于有接管协议的能力，这是可升级架构的信任边界；
- 标准 `TimelockController` 的延迟可以通过它自身的治理修改，48h / 72h 是部署配置而不是不可更改的硬限制，生产环境需要监控 `MinDelayChange`；
- 上线主网前的检查清单见 [PRD §10](PRD.md)。
