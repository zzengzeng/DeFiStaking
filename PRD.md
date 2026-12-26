# ERC20 (Staking) 协议需求规格说明书 v1.2.1

> **v1.2.1 修订说明（2026-12-26，评审 2026-12 轮 N3）**
>
> - **§3.1 / §4.5**：明确速率上限策略——`scheduleRewardsX` 超cap回滚（时长由治理填写，可改参数），`reanchorRewardsX` 超cap clamp（无可调参数）；补充大预算（`> MAX_REWARD_RATE_X × MAX_REWARD_DURATION`）须走 `reanchorRewardsX`。
> - **§4.5 / §8.1**：新增 `RewardRateCapped` 事件，重锚截断时发出，标明请求速率、实际速率与顺延到下一期的预算。
> - **§10.4**：F02 补充截断事件与对应测试。

> **v1.2.0 修订说明（2026-12-11）**
>
> - **§3.1**：新增 `MIN_UNPAUSE_COOLDOWN = 1 hours`、`MAX_PAUSE_DURATION = 72 hours`、`REPAUSE_COOLDOWN = 48 hours`、`EMERGENCY_MAX_DURATION = 7 days`；`UNPAUSE_COOLDOWN` 构造参数新增上限约束（必须 < `MAX_PAUSE_DURATION`）。
> - **§3.2**：新增存储变量 `lastUnpauseTime`（解除暂停时间戳，用于再暂停冷却）、`emergencyAt`（紧急模式激活时间戳，用于超时停机）。
> - **§5.5**：紧急退出不再没收奖励（`_forfeitRewards` 已移除）；用户本金退出后奖励保留在账本，停机后可领取。
> - **§6.1**：移除"Emergency 放弃奖励回流 B 预算"的路由（奖励不再没收）。
> - **§7.1**：状态矩阵新增 `timeoutShutdown` 行；`pause` 列新增再暂停冷却约束；`withdraw` 列新增暂停超时豁免。
> - **§7.2**：暂停最长持续 `MAX_PAUSE_DURATION`（72h），满 72h（>=）起本金可退出且免罚金/手续费；**超时后同时放开领奖并豁免最小领奖额（`claimA` / `claimB` / `forceClaimAll`）**，确保治理失效时已赚取的奖励不被永久冻结（P2）；解除暂停后 `REPAUSE_COOLDOWN`（48h）内不得再次暂停。
> - **§7.3**：紧急模式激活时记录 `emergencyAt`；满 `EMERGENCY_MAX_DURATION`（7天）后任何人可调用 `timeoutShutdown()` 推进到停机，不再依赖治理活性。
> - **§7.6**：`recoverToken` 允许全额回收协议不记账的代币（`safeTransfer`，不经 FOT 校验）；收款地址维持仅排除零地址与 Core，不限定国库（决策 L-1）；删除 `TokenRecoveryRestricted` 错误。
> - **§8.1**：`EmergencyWithdrawn.rewardsRetained` 字段语义改为"退出时保留的奖励"（不再没收）；`RewardForfeited` 事件从生产代码移除。
> - **§8.2**：新增错误 `UnpauseCooldownTooLong`、`RepauseCooldownActive(uint256)`、`EmergencyTimeoutNotReached(uint256)`。
> - **§10.4**：审计 PoC #2（暂停冻结退出）、#3（Emergency 没收奖励）已关闭；F07（没收核销）随 `_forfeitRewards` 移除而废弃。
> - **§10.1 / §10.3**：`forceClaimAll` 降级兑付先到先得列为已知取舍，并修正"暂停超时允许部分兑付"的错误描述（暂停超时仅豁免 minClaim，仍为足额支付）（决策 L-2）。
> - **§3 / §10.1 / §10.3**：明确 `MAX_REWARD_RATE` 为数量级护栏与重锚时长推导依据，而非经济上限，列入已知取舍，并新增排期年化监控（决策 L-3）。
> - **§10.1**：明确坏账在正常操作下不可达（由排期整窗预留、同步扣减、调拨仅限闲置预算等机制保证，并由不变量持续验证），坏账逻辑保留为防御性兜底（决策 L-4）。
> - **§3.2 / §7.4 / §8.2**：`shutdownFinalized` 明确为终止标志，两池本金均为 0 的 finalize 成功后再次调用以 `AlreadyFinalized` 回滚（与实现对齐，取代原"任何时候都可重复调用"的表述）；稳态前的重复调用仍须幂等；错误清单补充 `AlreadyFinalized`。
>
> **v1.1.18 修订说明（2026-12-09）**
>
> - **§1.2**：单调性原则改为仅约束终局链 Normal → Emergency → Shutdown，Paused 作为临时状态不纳入。
> - **§4.4**：WADP 新增"旧起点封顶"——超过 `FEE_TIER_2`（180 天）的资历不能转移给新资金，防止老仓位无限庇护新资金免手续费。修正示例计算：200 天封顶为 180 天，与新资金平均后新起点约 90 天。
> - **§5.3.2 / §5.3.3**：罚金与手续费公式改为 `Math.mulDiv(..., Math.Rounding.Ceil)` 向上取整，防止小额提现零手续费漏洞（PoC #6）。
> - **§5.3.2**：Early Exit 取消奖励没收，改为"仅收罚金、奖励保留"。理由：`claimB` 在锁定期内可用，用户可先领奖再退本，没收形同虚设。
> - **§5.4**：CompoundB 新增业务 TVL cap 检查，仅豁免 `minStakeAmountB`（PoC #8）。
> - **§7.4**：Shutdown 下 Pool B 免罚金、免手续费、免没收奖励（单调性原则）。
> - **§10.4**：审计 PoC #4（Shutdown 免罚金）、#5（Early Exit 奖励保留）、#6（手续费 Ceil）、#7（WADP 资历封顶）、#8（Compound 尊重 TVL cap）已关闭并转为回归测试。编号统一按决策表顺序。
>
> **v1.1.16 修订说明（2026-12-08）**
>
> - **§1.5（新增）**：存储布局规则——`DualPoolBase` 为唯一共享存储根，Core 与模块逐槽一致；其他合约禁止线性状态；模块私有状态必须用 ERC-7201；CI 规则 A/B 强制。
> - **§1.4**：组件表新增 `DualPoolBase`。
> - **§10.4**：审计 PoC #1（模块存储冲突）关闭，回归测试见 `test/ModuleStorage.t.sol`。
>

> **v1.1.15 修订说明（2026-12-08）**
>
> - **§2.1.1 第 6/10 条、§10.5**：`ADMIN_ROLE` 单例改由代码强制（`setAdmin` 替换式授予 + `currentAdmin()` getter）；"无法枚举"不等于"无法链上检查"，角色核对改为"已知地址链上断言 + `RoleGranted`/`RoleRevoked` 事件日志重建全集"。
> - **§3.1**：`UNPAUSE_COOLDOWN` 由构造函数强制下限 `MIN_UNPAUSE_COOLDOWN = 1 hours`。
> - **§3–§9**：伪代码与表格中不存在的 `PoolBWadpLib`、`FOTTransferLib` 统一改为实际内部函数 `_updateWADP`、`_transferGross`；删除不存在的 `walletReceiveAfterFee`。
> - **§5 / §9**：ERC1820 措辞统一为"部署前链下核验"，不暗示合约内存在探测。
> - **§10.4**：修正 F01 取整描述（指数向下、pending 预留向上）；F13 改为已实现（`RewardIndexCapacity`）；新增审计 PoC 1–8 状态行。
>

> **v1.1.14 修订说明（2026-12-08）**
>
> - **§1.4**：移除不存在的 library 列表，改为描述模块内联函数的实现形态。
> - **§2.1.1 / §10.5**：修正 `getRoleMemberCount` 断言为"链下核对"（当前代码使用 `AccessControl` 而非 `AccessControlEnumerable`，无法链上枚举角色成员）。
> - **§2.2**：移除未实现的 ERC1820 注册表检查，改为"部署审查项"，明确代码实际执行的资产准入检查。
> - **§3.1**：修正 `UNPAUSE_COOLDOWN` 为构造参数而非固定值，更新构造函数签名。
> - **§10.4**：更新实现状态，标记 F01-F10 已实现，移除对不存在文件 `Implementation-review-2026-10-22.md` 的引用。
>
> **v1.1.13 修订说明（2026-11-28）**
>
> - **§7.4**：`forceShutdownFinalize` 补齐实现级约束——门面 48h 接入、`feeRecipient` 零地址防护、幂等与"完成事件仅一次"语义、catch-up 不完整时先 crank、TokenA 盈余不参与清扫、orphan 裁剪前提、按池 orphan 裁剪（与实现对齐，取代原"跨池保守性"）、`shutdownAt` 不变量、FOT 清扫影响、真实时间宽限、`periodFinish` 语义。
> - **§2.1.1**：48h 门面 wrapper 清单补充 `forceShutdownFinalize` / `claimFees` / `resolveBadDebt` / `reanchorRewards`。
> - **§3.1**：新增 `SHUTDOWN_GRACE_PERIOD = 365 days`、`SHUTDOWN_DEADLOCK_BYPASS = 1095 days`。
> - **§8.1 / §8.2**：新增 `OrphanTrimmed` 事件与 `NotShutdown` / `GracePeriodNotMet` / `StillStaked` / `UserLiabilitiesUnfunded` / `PrincipalADeficit` 错误；`BOOKED_EXCEEDS_PENDING` 统一映射到既有 `BookedRewardsExceedPending()`。
> - **§10.4 / §10.5**：F06 补充验收项；文档项补充 finalize 后用户仍可退本/领奖的公告要求。
>
> **v1.1.12 修订说明（2026-11-27）**
>
> - **§8.1**：澄清 `FacadeExecuted` 的原子性语义——与 Solidity 事件标准行为一致，当后续 Core 调用 revert 时该事件会一并回滚；移除"调用意图在 revert 后仍保留"的要求。失败意图的追踪改由 TimelockController 自身的 `CallScheduled` / `CallExecuted` / `CallCancelled` 事件链承担（与 Aave / Compound / OZ Governor 生态的标准监控模型对齐）。facade 严禁使用 try/catch 吞掉 Core 的 revert，以避免破坏 Timelock 的状态机。
> - **§4.5**：重锚章节更名并补齐实现级约束——分支优先级（`rawRate == 0` 必须先于正速率分支，禁止先写 `rate = rawRate` 再校验）、无预算行为（`NoRewardBudget`）、活跃窗重锚不得改变剩余时长、微排放会提前结束窗口、活跃窗正速率分支不改 `periodFinish` / `lastUpdateTime`、忽略 `rewardDurationX`、`remainingTime` 上界归纳、微排放单位前提。
> - **§6.2**：`reanchorRewardsX` 明确无预算回滚、活跃窗不能选时长、微排放对结束时间的影响与事件区分。
> - **§7.2**：暂停期由重锚创建或修改的窗口在 unpause 时同样只平移一次。
> - **§8.1 / §8.2**：新增 `RewardReanchored` 事件与 `NoRewardBudget` 错误。
> - **§10.4**：F02 补充活跃窗口重锚验收项。
> - **§10.5**：文档项补充活跃窗降速与结束时间前移的用户披露。
>
> **v1.1.11 修订说明（2026-11-25）**
>
> - **§2.1.1**：补齐治理门面与 Timelock 的收口要求——Timelock 自身 `admin` / `DEFAULT_ADMIN_ROLE`、proposer / canceller / executor 配置、门面构造不变量、门面包装边界（超级锁与常规 wrapper 的关系）、`ADMIN_ROLE` 单例。
> - **§6.2**：明确 `cancelRewardScheduleX` + `scheduleRewardsX` 同 batch 组合的边界与披露要求。
> - **§7.1**：状态矩阵补充 `claimFees`、`resolveBadDebt`、`rebalanceBudgets`（独立为"仅搬预算"行）、参数 setters、超级治理入口、`forceShutdownFinalize` 行；拆原"预算调拨"行；rebalanceBudgets 仅 Normal/Paused 经 ≥48h 可用，Emergency/Shutdown 一律回滚 WrongState（与实现对齐，见 §7.1）。
> - **§7.6**：补充 `recoverToken` 收款地址约束。
> - **§8.1**：新增治理门面事件 `FacadeDeployed` / `FacadeExecuted`。
> - **§10.5**：补充 Timelock 自身管理权、角色成员数量、门面构造、收款地址、治理监控与签名者独立性的上线阻断项。
>
> **v1.1.10 修订说明（2026-11-24）**
>
> - **§6.2**：明确 `cancelRewardScheduleA/B` **不要求 badDebt 清零**（紧急止血语义：只改 rate/finish/lastUpdate，不移动资金）；`availableRewards == 0` 但 `periodFinish > effectiveTime` 时仍允许执行（`remainingBudget = 0`）；无活跃窗口回滚 `NoActiveWindow`。
> - **§7.1**：状态矩阵补充 `recoverToken` 行：**不设状态守卫**，任何状态均按 ≥48h Admin 路径可调用。
> - **§2.2 / §7.6 / §10.2**：明确 `recoverToken` 结算策略——**TokenA 路径不结算**（独立于 B 账本），**TokenB 路径先完整结算两池**再检查 `badDebt` 与 `required`。
> - **§8.2**：自定义错误表按当前实现（`src/core/*.sol`）重新整理并统一命名；正文伪代码中的字符串错误消息仅作示意，规范错误名以 §8.2 为准。
>
> **v1.1.9 修订说明（2026-11-07）**
>
> - **§5.3.1 / §5.3.2 / §5.4 / §5.5**：状态守卫顺序统一为「先 Emergency，再 Paused」，与代码一致；Emergency 状态下错误类型从 `PausedStatus` 改为更精确的 `EmergencyStatus`。
> - **§8**：事件 `ForceClaimed` 更名为 `ForceClaimedAll`，与代码一致。
> - **§8**：`ShutdownActivated` 增加 `currentTime` 字段，与代码一致。
> - **§8**：新增自定义事件 `UnpausedAt(address indexed sender, uint256 frozenAt, uint256 delta, uint256 currentTime)`，替代 OZ 的 `Unpaused`（记录完整的恢复信息）。
>
> **v1.1.8 修订说明（2026-11-07）**
>
> - **§5.5**：明确 `_forfeitRewards` 的 `pending/booked` 覆盖检查在账本损坏时 revert，属于 §7.3「边界」的账本损坏场景，不属于"既有 badDebt 缺口只报告"。
> - **§5.5**：明确**跨池吸收**语义：`E` 同时包含两池 badDebt，放弃的奖励不按池隔离。
> - **§5.5**：明确伪代码中的 `user` 均指 `msg.sender`，紧急退出不允许代他人操作。
> - **§5.5**：`emergencyWithdrawA` 补转出后 TokenA 本金覆盖检查。
> - **§5.5**：补充完整计提失败时先 `crankCatchUpPool` 再重试的说明。
> - **§5.5**：明确紧急退出不更新 `lastClaimTime`，共享冷却只在 claim/compound/forceClaim 成功时更新。
>
> **v1.1.7 修订说明（2026-11-07）**
>
> - **§5.2**：`bookedUserRewardsA/B` 的扣减从步骤 10 前移到步骤 6，与 `totalPending` 同步，保持 CEI 与账本一致性。
> - **§5.2**：`compoundB` 增加 `bookedUserRewardsA >= rA`、`bookedUserRewardsB >= rB` 显式守卫。
> - **§5.2**：明确 `compoundB` **豁免 `minClaimAmount`**（无现金流出、无 dust 攻击面）。
> - **§5.2**：补充"负债转本金"的不变量守恒说明（pending 减少 = totalStakedB 增加，available 不变）。
>
> **v1.1.6 修订说明（2026-11-06）**
>
> - **§5.4**：`claimA/claimB` 增加 `totalPendingX >= reward`、`bookedUserRewardsX >= reward` 显式守卫，避免异常状态下抛底层 panic。
> - **§5.4**：明确 `forceClaimAll` 健康态是"全有或全无"：任一非零池低于 `minClaimAmount` 则整笔回滚，用户应改用 `claimA/claimB`。
> - **§5.4**：明确 Shutdown 下 `forceClaimAll` 一律走降级分支，即使 `badDebt == 0` 也不调用 `_assertInvariantB`。
> - **§5.4**：明确任一池 `badDebt > 0` 会同时阻断 `claimA`/`claimB`，前端必须提示用户改用 `forceClaimAll`。
>
> **v1.1.5 修订说明（2026-11-06）**
>
> - **§8**：`Staked` 事件对齐当前实现签名 `Staked(address indexed sender, Pool indexed pool, uint256 received, uint256 time)`。
> - **§5.3.2**：Early Exit 显式补 `amount > 0 && amount <= userStakedB[user]`；明确 `penaltyFeeBP == 0` 时仍没收全部未领 B 奖励，并要求前端披露。
> - **§5.3.3**：`stakeTimestampB` 防御检查补充 `<= block.timestamp`，避免下溢。
>
> **v1.1.4 修订说明（2026-11-06）**
>
> - **§8**：明确 `Paused` / `Unpaused` 沿用 OZ `Pausable` 原生签名 `(address account)`；暂停时间点通过 `pausedAt` / `unpauseAt` 读取，不写入事件。
> - **§5.3**：`withdrawB` 在 Early Exit / Mature 两个分支中，全额退出后必须清零 `unlockTimeB[user]` 与 `stakeTimestampB[user]`。
> - **§5.4**：`claimA/claimB` 在 `shutdownMode` 下豁免 `minClaimAmount`；非 Shutdown 仍严格校验。
> - **§5.2**：明确 `compoundB` 豁免 `minStakeAmountB`（无外部转账、无 dust 攻击面），但不豁免 `MAX_REWARD_SHARES_B` 与奖励数值硬上限。
> **v1.1.3 修订说明（2026-11-06）**
>
> - **§5.4**：`claimA/claimB` 恢复 `_updateGlobalA/B + _settleUserX` 步骤；明确跨池 `badDebt` 检查需要两池都先计提（与 §10.2 "结算对应池" 的关系：结算是目标池，计提更新是两池）。
> - **§5.5**：补 `emergencyWithdrawB` 完整伪代码（守卫、结算、本金覆盖、奖励核销、清零 B 锁/WADP、事件）。
> - **§5.3**：明确 `withdrawB` 的 Early Exit / Mature 分支条件，以及 Shutdown 下沿用同一分支。
> - **§5.3.1**：明确 `withdrawA` 只校验 TokenA 本金覆盖，**禁止调用 `_assertInvariantB()`**。
> - **§5.4**：`forceClaimAll` 明确健康路径调用 `_assertInvariantB()`，降级路径不调用。
> - **§3.1**：新增 `CLAIM_COOLDOWN`、`FEE_TIER_1`、`FEE_TIER_2` 常量，明确 `claimCooldown` 不可调。
> - **§5.3.3**：补充 `withdrawB` 转出前后 B 本金覆盖检查、`stakeTimestampB == 0` 守卫。
> - **§5.3.2**：明确 Early Exit 部分退出时仍放弃全部未领 B 奖励。
> - **§5.1**：区分 `stakeA`（只查 TokenA 覆盖）与 `stakeB`（`_assertInvariantB`）的终检。
>
> **v1.1.2 修订说明（2026-11-06）**
>
> - **全新部署**：本项目为全新部署，无历史状态需迁移。移除 `dustA` / `dustB`、`DUST_TOLERANCE` 及 `DustAccumulated` 事件；指数取整余数只体现为 `orphan pending`（留在 `totalPendingX`），不再回灌预算。
> - 统一不变量、`recoverToken`、`forceClaimAll`、`forceShutdownFinalize` 中的 required 公式，去掉 `dust` 项。
> - **§6.2**：`scheduleRewards` 增加前置条件 `periodFinishX <= T`；活跃窗口必须走 `reanchorRewards`，禁止覆盖。
> - **§4.2**：`bookedUserRewardsX` 的递增下沉到 `_settleUserX` 内部，禁止调用方自行补写。
> - **§4.1.1**：新增状态不变量 `paused ⇒ pausedAt != 0`；明确 `crankCatchUpPool` 的 `complete` 语义。
> - **§3.2**：明确每个财务入口的终末检查须同时校验 `badDebtX <= totalPendingX`。
> - **§8**：明确事件时间字段一律使用真实 `block.timestamp`，不参与会计。
>
> **v1.1.1 修订说明（2026-11-04）**
>
> - **§2.1**：明确 Operator 必须由多签合约持有（生产环境 ≥2-of-3），禁止单签热钱包
> - **§7.3**：明确 `enableEmergencyMode` 入口下 `pausedAt` 的赋值语义 —— Normal → Emergency 同步写入 `block.timestamp`；Paused → Emergency 保持原 `pausedAt` 不变
> - **§6.2**：明确本项目**不保留**旧 `notifyRewardAmountX(amount, duration)` 兼容入口，所有 Operator 注资统一走 `fundRewardsA/B`
> - **§10.5**：新增生产部署安全检查清单（Operator/Admin/模块/参数/Token/监控/文档/验证）

## 1. 文档概览

### 1.1 架构概述

本协议实现一个**平行双池（Parallel Dual-Pool）复合奖励质押系统**：

* **Pool A（基础池）**：质押 TokenA → 产出 TokenB 奖励。
* **Pool B（收益池）**：质押 TokenB → 产出 TokenB 奖励（复利池）。
* **核心记账模型**：采用**负债累积模型（Liability Accumulation Model）**，通过全局指数 `accRewardPerToken` 与用户快照实现收益线性确权。
* **时间加权算法**：引入 **WADP (Weighted Average Deposit Period)**，通过时间加权平均值更新持仓起点，防止恶意稀释费率。
* **放大因子**：保留币值刻度 `PRECISION = 1e18`；奖励指数专用刻度为 `REWARD_PRECISION = 1e45`。奖励指数、用户快照、earned及预览统一使用后者，并受总份额硬上限及指数表示空间约束（§3.1、§4.1、§4.5），乘除使用完整精度 `Math.mulDiv`。

### 1.2 核心设计原则

| 原则 | 说明 |
| --- | --- |
| **CEI 优先** | 严格遵循“检查-效果-交互”顺序（支持 FOT 代币的特定函数除外，详见具体声明）；所有外部 Token 转账必须在合约状态变量写入之后执行。 |
| **非重入保护** | 所有涉及资产变动或状态修改的Core外部入口，包括crank、暂停及继承的角色/所有权入口，必须共享同一 `nonReentrant` 边界；模块沿用Core存储中的锁，不在已加锁调用链中重复加锁。 |
| **资产覆盖不变量** | **TokenB 账目覆盖不变量** 与 **TokenA 本金覆盖** 共同约束资金安全；BadDebt仅记录未获预算支持的已确权奖励，不是现金，所有实际支付仍须保护用户资金。 |
| **最小权限** | 遵循最小特权原则。治理性操作（调拨、费率、升级）的延迟由 **链上标准 `TimelockController`（或 Safe→Timelock）** 执行，目标最小延迟 **≥48h**（见 **§2.1.1**）。 |
| **安全降级与响应分离** | 阻断性操作（暂停、开启紧急模式）**0h 延迟**；解除普通暂停和治理提取资产**≥48h 延迟**。Emergency与Shutdown不可撤销，不存在取消终态模式的入口。 |
| **不变量弹性豁免** | 普通金融操作执行严格检查；暂停/开启紧急模式不得被已有缺口阻断；独立A退本、紧急退本及部分兑付按各自资金保护规则降级，不把原有B缺口作为阻断全部退出的理由，也不豁免真实本金覆盖。 |
| **WADP 防套利** | 任何追加质押行为必须通过时间加权算法重算持仓起点，严禁通过 1 wei 追加重置费率阶梯。 |
| **TVL 校验完整性** | 所有 Stake 操作的 Cap 检查必须包含 **“真实入账的拟新增量”**，防范闪电贷瞬时攻击与 FOT 额度虚占。 |
| **空池重锚与预算守恒** | 空池不释放奖励；开启/取消/重排及过期重锚仅走48h治理，使用统一有效计息时间 `effectiveTime`，满足 **`rate ≤ MAX_REWARD_RATE_X`、`rate × duration ≤ availableRewardsX`**。注资、质押、复投、罚金回流及调拨均不隐式重排；余数留在预算（见 **§4.5**、**§6.2**）。 |
| **用户奖励账本对账** | Core 维护 `bookedUserRewardsA/B`（各池 `userInfo*.rewards` 之和），与 `totalPending` 对账，支撑停机 `forceShutdownFinalize` 与 orphan pending 清扫（见 **§3.2**、**§7.4**）。 |
| **FOT 税费由用户承担** | 入账与出账均不由池子补贴 FOT 税；`maxTransferFeeBP` 对称封顶；前端须展示「合约转出额 vs 预计到手」（见 **§4.6**）。 |
| **终局状态越往后、对用户越宽松（单调性原则）** | 协议终局状态按 Normal → Emergency → Shutdown 演进，每后一状态对用户的退出条件必须**不严于**前一状态。Emergency 已免除本金罚金，Shutdown 作为最末状态，不得比 Emergency 更严格。具体体现：**本金优先于奖励**：Emergency 与 Shutdown 下，只要退本前后均满足 `balanceB >= totalStakedB`，奖励/费用/预算账目缺口不得阻断本金退出；缺口由奖励侧承担或等待 `resolveBadDebt` 补足。Shutdown 下 Pool B 视为全部解锁——不收提前退出罚金、不收到期手续费、不没收奖励。未来新增终局状态须按此原则校验。**Paused 是临时、可撤销的状态**，由 P1"退出权最终可达"和 #2 的 72h 上限约束，不纳入单调性链。 |

### 1.3 文档范围

本文档覆盖：角色与权限、资产隔离（TokenB 会计不变量）、状态变量、数学公式（WADP 与重锚）、详细功能需求（Stake/Withdraw/Compound/Emergency）、奖励通知与预算调拨、手续费阶梯、安全矩阵、事件系统、边界场景剖析。

**不覆盖**：前端实现、链下 Keeper 调度、多链部署差异。

**覆盖（治理部署）**：主路径为两个 **OpenZeppelin `TimelockController`**，分别负责48h常规治理与72h超级操作；治理门面通过不可变地址鉴权，再调用Core受控入口；细节见 **§2.1.1**。

### 1.4 链上实现架构与组件约定

| 组件 | 职责 |
| --- | --- |
| **`DualPoolBase`** | 唯一共享存储根：`DualPoolStorageLayout`、`Pausable`、`Ownable`、`AccessControl`、`ReentrancyGuard` 及 `currentAdmin` / `adminModule` / `userModule`；Core 与全部模块都必须继承，见 §1.5 |
| **`DualPoolStaking`（Core）** | 角色、路由、`delegatecall` 至模块、`_assertInvariantB`、Operator 0h 入口 |
| **`DualPoolUserModule`** | `stake*` / `withdraw*` / `claimA` / `claimB` / `compoundB` / `forceClaimAll` / `emergencyWithdrawA/B`；维护 `bookedUserRewards*` |
| **`DualPoolAdminModule`** | 纯奖励注资、治理排期与setter、`forceShutdownFinalize`、`resolveBadDebt` 等；旧 `notifyRewardAmount*` 兼容入口不得继续重排 |
| **`DualPoolStakingAdmin`** | Timelock 可调用的Admin门面；以不可变 `timelockGovernance` / `timelockSuper` 分别鉴权48h常规与72h超级wrapper，不采用Ownable门面 |

> **实现形态**：当前版本采用模块内联函数而非独立 library。WADP 计算（`_updateWADP`）、费率计算（`_feeBP`）等逻辑直接定义在 `DualPoolUserModule` 中；重锚逻辑在 `DualPoolAdminModule` 中。若未来拆分为 library，须保证存储布局与 delegatecall 语义兼容。


### 1.5 存储布局规则（强制）

Core 不可升级而模块可经 72h 超级治理替换，模块以 `delegatecall` 在 Core 存储上执行，因此模块与 Core 的线性存储布局必须**逐槽一致**，否则模块写入会覆盖 Core 的 owner、角色或模块指针（审计 PoC #1）。

1. **唯一存储根**：Core 的全部线性状态只能在 `DualPoolBase` 及其父合约（`DualPoolStorageLayout` / `Pausable` / `Ownable` / `AccessControl` / `ReentrancyGuard`）中声明。Core（`DualPoolRoles`、`DualPoolStaking`）与所有模块都必须继承 `DualPoolBase`。
2. **禁止线性状态**：`DualPoolRoles`、`DualPoolStaking`、任何模块及测试 harness 不得声明线性状态变量；共享基类不得声明 `immutable`（immutable 存于各自字节码，模块中读取恒为默认值）。
3. **模块私有状态**：新模块需要的私有状态必须使用 ERC-7201 命名空间（`@custom:storage-location erc7201:dualpool.storage.<module>.<version>`），slot 常量须有测试校验公式；同一命名空间的 struct 只允许来自一份源文件，跨版本只可追加字段。模板见 `test/ModuleStorage.t.sol`。
4. **部署后冻结**：主网部署后 `DualPoolBase` 线性布局永久冻结，不得增删、重排；替换模块前须通过下述 CI 检查。
5. **CI 强制**（`script/check-storage-layout.mjs`，经 `check-storage-layout.sh` 调用）：
   * **规则 A**：每个模块及 `EngineHarness` 的布局必须与 Core **完全相同**（命名空间存储不出现在布局中，因此规则 A 只拦线性变量）。
   * **规则 B**：Core 及各模块布局与 `snapshots/` 快照一致；仅在部署前、且变更有意为之时用 `--update` 更新快照。

---

## 2. 项目范围与角色定义

### 2.1 角色与权限模型

| 角色 | 获取方式 | 核心权限 | 响应要求 (Timelock) |
| --- | --- | --- | --- |
| **Owner（`DEFAULT_ADMIN_ROLE`）** | 部署后交接至治理门面；Core的Ownable owner同样交接 | 模块指针（`setUserModule` / `setAdminModule`）、`setAdmin` / `setOperator` 等超级配置；DEFAULT_ADMIN_ROLE与Ownable owner不是同一种权限 | **≥72h**：由超级Timelock调用门面超级wrapper |
| **Admin（`ADMIN_ROLE`）** | 授予治理门面；以不可变 `timelockGovernance` 鉴权常规调用 | 奖励排期/取消/过期重锚、风险参数、`recoverToken`、`rebalanceBudgets`、`unpause` 等 | **≥48h**：须由常规Timelock `schedule` → 到期 `execute` 再调用门面→Core |
| **Operator（`OPERATOR_ROLE`）** | 经72h超级路径授予**多签合约（生产环境强制 ≥2-of-3）**；禁止单签热钱包 | **`pause()`、`enableEmergencyMode()`、纯注资 `fundRewardsA/B`**；纯注资不经治理门面 | **0h**（防御性/注资类）；不得指定新周期、重排旧预算或通过其他用户入口间接重排 |
| **User** | 任意地址 | `stakeA`/`stakeB`、`withdrawA`/`withdrawB`、`claimA`/`claimB`、`compoundB`、`forceClaimAll`、`emergencyWithdrawA`/`emergencyWithdrawB` | — |

#### 2.1.1 标准 Timelock 管 Admin（推荐主路径）

1. **时间锁合约**：采用两个OpenZeppelin **`TimelockController`**（可与 **Gnosis Safe** 串联：Safe投票通过 → Timelock `schedule` → 延迟届满 → `execute`）。常规治理部署 `minDelay ≥48小时`，超级治理部署 `minDelay ≥72小时`。生产须核对各锁proposer/executor/canceller配置、撤销临时管理权限，并监控后续延迟与角色变化。
2. **治理门面**：`DualPoolStakingAdmin` 以不可变 `timelockGovernance` / `timelockSuper` 鉴权；构造参数为 `(coreAddress, timelockGovernance, timelockSuper)`。Core将 `ADMIN_ROLE`、`DEFAULT_ADMIN_ROLE` 与Ownable owner交给该门面。常规setter路径为48h锁 → `onlyGovernanceTimelock` wrapper → Core `onlyRole(ADMIN_ROLE)`；模块/角色等超级入口必须经72h锁 → `onlySuperTimelock` wrapper → Core超级权限。
3. **运维与 0h 路径**：`pause`、`enableEmergencyMode`、纯注资 `fundRewardsA/B` 保留在 **Core** 上且为 **`OPERATOR_ROLE`**，由独立热钱包/运维多签持有。旧 `notifyRewardAmount*(amount,duration)` 如保留，只接受 `duration == 0` 并转至相同fund路径；非零duration回滚。开启、取消、重排和过期重锚另走48h治理，不可在注资后由stake/compound等入口自动完成。
4. **治理时间锁与信任边界**：继续使用标准OpenZeppelin **`TimelockController`**（`schedule` → 延迟 → `execute` / `cancel`）。标准锁允许经其自身治理调用 `updateDelay`，因此48h/72h是部署与运行治理约束，并非标准合约不可降低的永久硬下限；不引入定制锁。审计与运维同时核对 `CallScheduled` / `CallExecuted` / `Cancelled` / `MinDelayChange` 和角色变化。Super经延迟替换模块仍有接管协议的能力，属于升级架构的信任边界。
5. **继承入口不得形成旁路**：`ADMIN_ROLE` 和 `OPERATOR_ROLE` 均由 `DEFAULT_ADMIN_ROLE` 管理（`_setRoleAdmin(ADMIN_ROLE, DEFAULT_ADMIN_ROLE)`、`_setRoleAdmin(OPERATOR_ROLE, DEFAULT_ADMIN_ROLE)`）。Core 必须覆盖全部继承入口：
   * `grantRole` / `revokeRole`：直接 revert，强制角色变更走 `setAdmin` / `setOperator`，保证每次变更都有专用事件可索引。
   * `renounceRole`：直接 revert，防止超管或管理员单方面放弃角色。
   * `renounceOwnership`：直接 revert，owner 身份不得烧毁。
   * `transferOwnership`：仅 `DEFAULT_ADMIN_ROLE` 可调用，并调用内部 `_transferOwnership`，避免父合约 `onlyOwner` 被重复检查。
   * `transferSuperAdmin(address)`：新增函数，原子完成 `DEFAULT_ADMIN_ROLE` 与 `Ownable` owner 的交接；拒绝零地址与自转让；不迁移 `ADMIN_ROLE` / `OPERATOR_ROLE` 持有者。
   以上覆盖入口必须共享重入锁，不能经 48h 常规 wrapper 绕过 72h 超级路径；不得直接放弃最后治理控制权。治理门面不提供通用任意调用 wrapper。部署者完成模块、参数和角色交接后撤销临时权限。

6. **Timelock 自身管理权收口（强制）**：两个 `TimelockController` 构造时 `admin` 必须传 `address(0)`，启用 self-administration；若初始化阶段临时授予了 `DEFAULT_ADMIN_ROLE`，上线前必须全部 renounce。部署检查须**链上断言**每把锁 `hasRole(DEFAULT_ADMIN_ROLE, 锁自身) == true`，且 deployer 及任何临时 admin `hasRole(...) == false`；由于 OZ `TimelockController` 基于 `AccessControl`（不可枚举），持有者全集须由 `RoleGranted` / `RoleRevoked` 事件日志重建并在部署文档中归档；`minDelay` 分别 ≥48h / ≥72h。标准 Timelock 允许经自身治理调用 `updateDelay`，因此该检查是**上线阻断项**，不是一次性部署检查；运行期须持续监控 `MinDelayChange` 与锁的角色变化。

7. **proposer / canceller / executor 配置（强制）**：OZ `TimelockController` 构造时会把每个 proposer 同时授予 `CANCELLER_ROLE`。生产必须显式决策并文档化：① 是否保留 proposer 自带取消权；② 若拆出独立 guardian canceller，须在构造后 `revokeRole(CANCELLER_ROLE, proposer)` 并单独授予；③ `EXECUTOR_ROLE` 建议授予 `address(0)` 以开放执行（任何人可在延迟届满后执行），或授予独立 keeper；不得留空导致治理无法执行。proposer / executor 与治理多签的对应关系须在上线文档中列明。

8. **治理门面构造不变量（强制）**：`DualPoolStakingAdmin(core, timelockGovernance, timelockSuper)` 必须校验 `core != address(0)`、`timelockGovernance != address(0)`、`timelockSuper != address(0)`、`timelockGovernance != timelockSuper`，且三个地址 `code.length > 0`；三者均为 `immutable`。任一条件不满足时构造回滚。`timelockGovernance` 必须同时以 `public immutable` 暴露 getter，供 Core 的 `resolveBadDebt` 绑定 payer（§7.5）。

9. **门面包装边界（强制）**：门面只包装 Core 的受控入口，**不提供通用任意调用 wrapper、不持有资金、不代持授权、不是 Ownable、不可升级**。`onlyGovernanceTimelock` 仅接受 `timelockGovernance`；`onlySuperTimelock` 仅接受 `timelockSuper`。**常规锁不得调用任何超级 wrapper。** 关于 `timelockSuper` 是否同时允许调用常规 wrapper，由部署决策显式写入上线文档：若允许，实现须为 `msg.sender == timelockGovernance || msg.sender == timelockSuper`；若不允许，超级治理执行常规操作也须经 48h 锁调度。两种选择都不得削弱 72h 档的独立审计与监控。

10. **`ADMIN_ROLE` 单例（强制）**：Core 的 `ADMIN_ROLE` 只能授予治理门面**一个**地址，`DEFAULT_ADMIN_ROLE` 与 `Ownable owner` 同理。`resolveBadDebt` 的 payer 绑定依赖 `msg.sender`（门面）的 `timelockGovernance()` getter；若存在第二个 `ADMIN_ROLE` 持有者，它可以实现不同 getter 把 payer 指向任意已给 Core 授权过的地址。**代码强制**：`setAdmin(newAdmin, true)` 为替换式授予——授予新持有者的同时撤销旧持有者，`currentAdmin()` 返回唯一持有者；`setAdmin(x, false)` 仅允许撤销当前持有者（否则回滚 `NotCurrentAdmin`）；`grantRole` / `revokeRole` 一律回滚。`DEFAULT_ADMIN_ROLE` 只能经 `transferSuperAdmin` 原子交接（同时撤销旧持有者），因此同样保持单例。部署与运行监控须**链上断言** `currentAdmin() == 门面`、`hasRole(ADMIN_ROLE, 门面)`、`hasRole(DEFAULT_ADMIN_ROLE, 门面)`、deployer 不持有任何角色、`owner() == 门面` 且无 pending owner，并以 `AdminUpdated` / `RoleGranted` / `RoleRevoked` 事件日志交叉核对。

> **关键操作 Timelock 要求（与上表一致，延迟在 Timelock 层落实）**
> * **0h (立即生效)**：`pause()`、`enableEmergencyMode()`、`fundRewardsA/B`及兼容的 `notifyRewardAmount*(amount, 0)`；注资不代表奖励周期开始。
> * **≥48h**：经 Timelock 调度的奖励排期/取消/重锚（`scheduleRewards`、`cancelRewardSchedule`、`reanchorRewards`）、`setFees`、`setLockDuration`、`setFeeRecipient`、`setMaxTransferFeeBP`、`setMinClaimAmount`、`setMaxTVLCap`、`setMinStakeAmount`、`setRewardDuration`、`setMinEarlyExitAmountB`、`activateShutdown`、`forceShutdownFinalize`、`recoverToken`、`rebalanceBudgets`、`claimFees`、`resolveBadDebt`、`unpause` 等 **Admin** 路径。门面必须为上述每一个函数提供 `onlyGovernanceTimelock` wrapper，不得遗漏、不得改用通用 call。
> * **≥72h**：逻辑/实现升级、`DEFAULT_ADMIN_ROLE` 转移等超级变更（按部署配置落实）。
> 
> 

### 2.2 资产隔离与 TokenB 不变量

**物理隔离与 ERC777 防御基线（强制）**

> **安全预警**：由于 `!isContract` 校验会误杀多签钱包和账户抽象（AA），系统采用**部署期资产准入**策略。TokenA / TokenB须为经过代码及权限审查的资产，不支持ERC777/自定义回调、rebase、reflection、发送方额外扣税或可任意阻断转账等破坏记账与退出的行为；代币代理升级与税率管理权限须纳入审查。部署期探测不替代共享重入锁，也不保证代币未来行为不会改变。

**资产准入检查（代码实现）**：Core 构造函数执行以下链上检查：

* **地址非零且有代码**：`stakingTokenA` / `stakingTokenB` / `rewardTokenB` 地址非零且 `code.length > 0`
* **TokenA ≠ TokenB**：防止同一代币同时作为质押和奖励资产
* **TokenB 精度 18 位**：`rewardTokenB.decimals() == 18`

> **ERC777 / 回调风险（部署审查项）**：当前代码未实现 ERC1820 注册表检查。ERC777 的 sender/recipient hook 可登记在用户或收款账户上，Token 地址未注册接口不证明 Token 没有 hook。实际 `transfer` / `transferFrom` 行为、资产管理权限与共享重入边界须在部署前通过代码审计确认。若目标链存在 ERC1820 注册表，部署者应在链下核验 TokenA / TokenB 及 Core 地址未注册 `ERC777TokensRecipient` / `ERC777TokensSender` 接口。

```solidity
require(address(stakingTokenA) != address(rewardTokenB), "A_EQ_B");
require(rewardTokenB.decimals() == 18, "TOKEN_B_MUST_BE_18_DECIMALS");

```

**TokenB 会计不变量**

为了确保系统在任何极端模式下（包括产生坏账时）逻辑可控，公式引入已记录 `BadDebt`；该值只对应已纳入pending但未获预算支持的奖励债务，不得用于掩盖外部资产损失：

$$BalanceB + BadDebt_{A} + BadDebt_{B} \ge TotalStakedB + TotalPending_{A+B} + AvailableRewards_{A+B} + UnclaimedFeesB$$

> **v1.1.2（全新部署）移除 `Dust`**：本项目为全新部署，无历史残值桶需要迁移，`dustA` / `dustB` 与 `DUST_TOLERANCE` 从状态、不变量和事件中全部移除。按§4.1的新奖励刻度及份额硬上限，正常计提的 `pendingDelta` 等于完整排放D，指数取整余数不再回灌预算，而是作为 `orphan pending` 留在 `totalPendingX`（见§3.2、§7.4）。

**TokenA本金覆盖**另须满足 `stakingTokenA.balanceOf(address(this)) >= totalStakedA`。各池还须保持 `bookedUserRewardsX <= totalPendingX`、`badDebtX <= totalPendingX`。
**两种口径须严格区分（强制）**：
- **健康态实物覆盖**：`badDebtA == badDebtB == 0`，不变量退化为 `balanceB >= required`，每一笔账目都有实际 TokenB 对应。
- **坏账态账面覆盖**：`badDebt > 0` 时，不变量只证明"余额 + 已记坏账"对得上账目，**不证明合约有足额现金**。例：余额 95、坏账 5、required 100，不变量通过，但可支付现金只有 95。
- **坏账态支付限制**：`badDebt` 永不视作现金。本金只按 `balanceB >= totalStakedB` 保护；`claimA/claimB` 在任一池 `badDebt > 0` 时回滚；`forceClaimAll` 只从 `balanceB − reserved` 中支付，逐池不超过 `totalPendingX − badDebtX`，未付部分保留为用户债权（§5.4）。
- **对外表述**：README、前端与运营文案不得把 `actual = balanceB + badDebt` 或 `totalPending` 描述为"可领取余额"；坏账存在时须分别展示"当前可领"与"待补足"。

> **`_assertInvariantB()` 行为规范（必须）**
> 普通金融操作校验失败时回滚；明确降级路径使用下文规定的资金保护，不得无条件跳过本金和用户账本检查。
> ```solidity
> function _assertInvariantB() internal view {
>     // balanceOf是外部Token查询，缓存返回值供本次检查使用。
>     uint256 balanceB = rewardTokenB.balanceOf(address(this));
>     
>     // actual = 余额 + 已记坏账，仅用于账目覆盖；badDebt > 0 时不代表可支付现金（见上方"两种口径"）。
>     uint256 actual = balanceB + badDebtA + badDebtB;
>     uint256 required = totalStakedB + totalPendingA + totalPendingB
>                       + availableRewardsA + availableRewardsB + unclaimedFeesB;
>     if (actual < required) {
>         revert InvariantViolation(actual, required);
>     }
> }
> 
> ```
> 
> 
> **生产环境安全约定**：普通金融操作末尾必须执行相应覆盖检查，不能为Gas优化移除。`balanceOf`涉及外部调用，Gas与可用性取决于Token实现及运行状态，不承诺固定开销。`view`函数不能emit；交易最终revert时先前日志也不会留存，监控必须主动读取余额/账本并检查失败交易。
>
> **明确例外**：`pause` / `enableEmergencyMode`仅写防御状态，不依赖Token查询、完整catch-up或不变量成功；公开crank只推进合法计提，不能因需修复的实物缺口而失去推进能力。正常/停机的A本金退出只依赖A本金覆盖与合法A账本，不能被B缺口阻断。紧急退本仍须保证对应Token余额足额覆盖全池本金；部分兑付按§5.4只核销实付并保留未付债权，不能增加原有缺口。上述路径可报告既有缺口，但不能跳过sender扣款、真实本金与用户记录保护。治理模块/权限修复不应被资产缺口阻断；治理提费、recover和停机清扫仍须满足各自资金保留条件。

**罚金路由与奖励保留（闭环逻辑）**

* **WithdrawA（正常路径）**：无锁、无本金手续费；仅扣减 `userStakedA` / `totalStakedA` 并全额转出 TokenA 本金。已确权奖励保留在 `rewardsA`，由 `claimA()` 单独兑付。
* **EmergencyWithdrawA / EmergencyWithdrawB**：仅退回本金，**奖励保留**在 `rewards` / `bookedUserRewards` / `totalPending`，不核销、不回流预算；进入停机后按正常路径领取（v1.2 决策 #3）。
* **WithdrawB（Early Exit 罚金）**：罚金留在合约内，计入 `availableRewardsB`；**奖励保留**，由 `claimB` 领取。
* **结果**：罚金在内部转入预算，不转出 TokenB；本金按实际 gross 转账；罚金回流不自动改变奖励排期。

自 v1.2 起不存在任何跨池奖励回流路径。

**不变量各项含义**

| 变量 | 含义 | 备注 |
| --- | --- | --- |
| `totalStakedB` | Pool B 全部质押本金之和 | TokenB |
| `totalPendingA/B` | 已排放未兑付奖励的保守负债预留，覆盖booked及合法未settle债权 | TokenB |
| `availableRewardsA/B` | 各池未确权奖励预算，含已排期未来承诺及未排余额 | **B 另含 Early Exit 罚金**；不能据此随意搬走活跃排期预算 |
| `badDebtA/B` | 完整排放确权后尚未获资金支持的奖励缺口 | 用户对应债权必须已纳入 `totalPending`；不能只记录坏账却遗漏债权 |
| `unclaimedFeesB` | 已产生但未提取的 Mature 提现手续费 | 提取后公式右侧同步减少 |

**recoverToken 受限规则（坏账敏感型）**

> 在系统存在坏账（`badDebt > 0`）时，严禁回收任何 TokenB，必须先通过 `resolveBadDebt` 补齐缺口。recover **不设状态守卫**（任何状态可调用），但 **TokenB 路径必须先完整结算两池**再检查 `badDebt` 与 `required`，避免 stale 账本放过本应阻断的回收；**TokenA 路径独立于 B 账本、不要求结算**。详见 §7.6。

```solidity
// TokenB：仅允许回收超额部分，且必须在 badDebt 清零前提下
require(badDebtA == 0 && badDebtB == 0, "BAD_DEBT_EXISTS");
uint256 requiredB = totalStakedB + totalPendingA + totalPendingB
                   + availableRewardsA + availableRewardsB + unclaimedFeesB;
uint256 balanceB  = rewardTokenB.balanceOf(address(this));
require(balanceB > requiredB, "NO_EXCESS_TOKEN_B");

```

---

## 3. 全量状态变量与映射定义

### 3.1 核心资产与常量

| 常量名 | 类型 | 值 | 说明 |
| --- | --- | --- | --- |
| `PRECISION` | uint256 | 1e18 | 保留的币值刻度；不再作奖励指数除数 |
| `REWARD_PRECISION` | uint256 | 1e45 | 奖励指数、用户指数快照、earned及预览的统一刻度；Core、模块和库必须一致 |
| `MAX_REWARD_SHARES_A / B` | uint256 | 各等于REWARD_PRECISION | 各池原始单位总本金的不可关闭数值硬上限；无普通治理setter，独立于业务TVL cap |
| `BASIS_POINTS` | uint256 | **10000** | 费率基数（1 BP = 0.01%），必须显式声明 |
| `MAX_EARLY_EXIT_PENALTY_BP` | uint256 | 2000 | 提前退出罚金上限（20%） |
| `MAX_WITHDRAW_BP` | uint256 | 500 | 到期提现费上限（5%） |
| `MAX_MIDTERM_BP` | uint256 | 500 | 中期提现费上限（5%） |
| `MAX_LOCK_DURATION` | uint256 | 90 days | 锁定期上限 |
| `MAX_DELTA_TIME` | uint256 | 30 days | 单次时间差上限，防溢出 |
| `MAX_CATCHUP_ITERATIONS` | uint256 | 50 | 单次调用的最大计提分片数；业务入口未完整推进时回滚，公开 crank 可分批保留进度 |
| `MAX_REWARD_DURATION` | uint256 | **365 days** | 治理指定奖励周期上限；旧notify已改为只注资 |
| `MIN_REWARD_DURATION` | uint256 | **1 days** | 治理指定奖励周期下限；治理重锚的微排放例外见§4.5 |
| `MAX_REWARD_RATE_A / B` | uint256 | 派生上界 | 由构造函数参数 **`maxTotalSupplyBForRewardRateCap`（>0，部署时一次性写入）** 与 `MAX_APR_BP`、`SECONDS_PER_YEAR` 推导；当前部署无正常setter，**禁止**使用运行时 `rewardTokenB.totalSupply()` 改变上界。**定位为数量级护栏（决策 L-3）**：防止治理误填离谱数值（例如多写数个零），**不作为经济上限**，通常远高于真实排期。同时作为 §4.5 重锚在排期已结束时推导发放时长的依据（`duration = ceil(budget / MAX_REWARD_RATE_X)`，限制在 `[MIN_REWARD_DURATION, MAX_REWARD_DURATION]`）。真正的发放约束是预算覆盖检查（`rate × duration ≤ availableRewards`）、`MIN_REWARD_DURATION` 与 48h Timelock 预告。超cap时：`scheduleRewardsX` 回滚，`reanchorRewardsX` clamp 并发出 `RewardRateCapped`（见 §4.5）。 |
| `MAX_MIN_CLAIM_AMOUNT` | uint256 | 1e17 wei | `minClaimAmount` setter 上限 |
| `CLAIM_COOLDOWN` | uint256 | **24 hours** | Claim / Compound / forceClaim 共享冷却；**不可调**（constant/immutable），变更需升级模块或重新部署 |
| `FEE_TIER_1` | uint256 | **90 days** | Pool B Mature 提现费率第一档边界：`holdingDuration < FEE_TIER_1` 用 `withdrawFeeBP` |
| `FEE_TIER_2` | uint256 | **180 days** | Pool B Mature 提现费率第二档边界：`< FEE_TIER_2` 用 `midTermFeeBP`，`>= FEE_TIER_2` 为 0 |
| `MIN_UNPAUSE_COOLDOWN` | uint256 | **1 hours** | `UNPAUSE_COOLDOWN` 构造参数下限；防止 pause 后立即 unpause |
| `MAX_PAUSE_DURATION` | uint256 | **72 hours** | 暂停最长持续时间；超过后本金可退出且免罚金/手续费（设计决策 #2） |
| `REPAUSE_COOLDOWN` | uint256 | **48 hours** | 解除暂停后再次暂停的最短冷却期（设计决策 #2） |
| `EMERGENCY_MAX_DURATION` | uint256 | **7 days** | 紧急模式最长持续时间；超过后任何人可推进停机（设计决策 #3） |
| `UNPAUSE_COOLDOWN` | uint256 | 构造参数 | 解除暂停的最短冷却期（immutable）；**构造时传入，范围 `[MIN_UNPAUSE_COOLDOWN, MAX_PAUSE_DURATION)`**，建议 24 hours |
| `SHUTDOWN_GRACE_PERIOD` | uint256 | **365 days** | Shutdown 后允许 `forceShutdownFinalize` 的最短真实时间；到期前无论是否有本金均不可清扫 |
| `SHUTDOWN_DEADLOCK_BYPASS` | uint256 | **1095 days** | 僵尸死锁旁路：满此后允许在仍有本金时执行 finalize，但只放宽"无本金"条件，不放宽用户本金/奖励的真实资金保护 |
| `SECONDS_PER_YEAR` | uint256 | **31536000** | 常量 |
| `MAX_APR_BP` | uint256 | 20000 | 200%，用于推导速率上限（immutable） |

> **UNPAUSE_COOLDOWN 声明规范**
> 作为 `immutable` 在构造时写入；构造函数强制 `MIN_UNPAUSE_COOLDOWN <= unpause_cooldown < MAX_PAUSE_DURATION`（即 `[1 hours, 72 hours)`），否则回滚 `UnpauseCooldownTooShort` / `UnpauseCooldownTooLong`。建议生产部署传入 `24 hours`，部署文档须记录实际值。

**Token Decimals 规范（强制要求 18位）**

构造函数必须校验 TokenB 精度，防止因精度不一致导致的不变量雪崩：

```solidity
require(rewardTokenB.decimals() == 18, "TOKEN_B_MUST_BE_18_DECIMALS");

```

**Core 构造函数（生产）** 签名为 `constructor(address stakingTokenA, address rewardTokenB, uint256 maxTotalSupplyBForRewardRateCap, uint256 unpause_cooldown)`，其中 `maxTotalSupplyBForRewardRateCap` 须与代币经济模型一致（通常取 TokenB **最大可流通量/硬顶**；Mock 环境可取足够大的常数），且 **必须 `> 0`**；`unpause_cooldown` 为解除暂停的冷却期（代码强制 ≥1 hours，建议 ≥24 hours）。

派生 `MAX_REWARD_RATE_X` 必须至少为1 wei/秒；使用完整精度乘除，并在每次治理排期/重锚时按§4.5验证整个候选窗口的指数表示空间。该cap按原设计部署固定；现有代码如仍暴露cap setter，应移除或明确拒绝，不能据此反向放宽本条。

对于TokenA，decimals不作统一18位限制，本金仍按原始最小单位记录；支持范围必须同时满足 `totalStakedA <= MAX_REWARD_SHARES_A`。B池同样受其数值硬上限约束。资产准入和前端须将该原始单位上限换算披露，不承诺任意精度下的任意质押量都能表示；36 decimals的100 A（原始量1e38）在本版上限1e45以内。

该硬上限覆盖所有增加本金的路径，包括FOT实收及compound；`maxTVLCap=0` 不能绕过。提高奖励精度而不限制原始总份额，仍可能重现零指数排放；仅限制TokenA decimals也不能替代本条。

**Pool 枚举类型**

```solidity
enum Pool { A, B } // 使用 enum 替代 string 节省 Gas

```

**核心布尔状态及全局控制变量声明**

下列名称表达逻辑状态；Core 继承 `Pausable` 时必须沿用 `paused()`，不得重复声明同名字段。`shutdownMode` 表示停机状态，实际激活入口为 `activateShutdown()`。

```solidity
// paused / paused() 复用 OpenZeppelin Pausable 的存储与 getter，不得重复声明
bool public emergencyMode;         // 紧急模式标志，单向不可逆
bool public shutdownMode;          // 停机模式标志，单向不可逆
uint256 public pausedAt;           // 最近一次 pause 时间戳
uint256 public unpauseAt;          // 最早允许 unpause 的时间戳
uint256 public shutdownAt;         // 停机时间戳
bool public shutdownFinalized;     // forceShutdownFinalize 首次达到"两池均无本金"稳态时置 true；用于完成事件去重，并作为终止标志：置 true 后 finalize 以 AlreadyFinalized 回滚。不参与资金计算
uint256 public terminalRewardTime; // Emergency激活时记录奖励冻结点；Shutdown沿用，不恢复
uint256 public lastUnpauseTime;    // 最近一次 unpause 时间戳，用于再暂停冷却（设计决策 #2）
uint256 public emergencyAt;        // Emergency 激活时间戳，用于超时停机判定（设计决策 #3）
uint256 public badDebtA;           // Pool A 坏账缺口
uint256 public badDebtB;           // Pool B 坏账缺口
uint256 public minClaimAmount;        // 合约初始值为 0（无门槛）；Admin 须在部署后尽早通过 setMinClaimAmount 设置（建议 ≥1e15 wei），上限 MAX_MIN_CLAIM_AMOUNT（1e17 wei）

```

> **实现形态**：`badDebtA/B` 可并入 `PoolInfo.badDebt`（每池一个），避免与结构体字段重复；`paused` 复用 `Pausable`；`minClaimAmount` / `feeRecipient` 等为全局参数。

统一奖励时钟：Emergency或Shutdown使用 `terminalRewardTime`；否则Paused使用 `pausedAt`，Normal使用真实 `block.timestamp`。Emergency从Paused进入时冻结于 `pausedAt`，否则冻结于激活时；锁仓、WADP、冷却、Timelock和清算宽限仍使用真实时间。

### 3.2 收益分发控制（Global Reward States）

| 变量名 | 类型 | 含义 | 单位 |
| --- | --- | --- | --- |
| `rewardRateA / B` | uint256 | 每秒释放奖励速率 | weiB/sec |
| `periodFinishA / B` | uint256 | 奖励周期结束时间 | timestamp |
| `lastUpdateTimeA / B` | uint256 | 上次全局结算锚点 | timestamp |
| `accRewardPerTokenA / B` | uint256 | 全局每原始单位累计收益指数（× REWARD_PRECISION） | — |
| `totalStakedA / B` | uint256 | 全池质押总量 | weiA / weiB |
| `availableRewardsA / B` | uint256 | 未释放奖励预算（**B 池含 Early Exit 罚金**） | weiB |
| `totalPendingA / B` | uint256 | 已排放未兑付奖励的保守负债预留，含未逐用户 settle 的债权与可能的 orphan | weiB |
| `unclaimedFeesB` | uint256 | **已收取但未被管理员提取的提现手续费** | weiB |
| `rewardDurationA / B`（`PoolInfo.rewardDuration`） | uint256 | 各池默认排放时长（秒）；仅供48h治理 `scheduleRewards*(0)` 使用；`0` 表示未设默认，治理须传显式duration或先设置默认；Operator注资不使用此值 | seconds |
| `bookedUserRewardsA / B` | uint256 | 链上汇总：该池所有 `userInfo*.rewards` 之和；**在 settle 时增加，在 claim / forceClaimAll / compound 时减少**；用于停机清算 | weiB |

> **实现形态（允许但需固定）**：上述 per-pool 字段可用单个 `PoolInfo` struct 或独立全局变量实现。若采用 struct，必须把 `bookedUserRewards` 一并纳入（`StakeTypes.PoolInfo` 现已包含 `bookedUserRewards`，字段顺序已冻结），且字段顺序在首次部署后不可变更（delegatecall 模块与 Core 共享槽位）。对外 getter 形状须固定：`PoolInfo public poolA` 自动生成的 getter 返回整条字段元组，**不能按字段单独调用 `poolA.tvlCap()`**；若希望 ABI 与 PRD 名称一致（如 `maxTVLCapA()` / `totalStakedA()`），必须额外编写显式 view getter。两种方式的 ABI 须在部署清单中固定并同步前端/索引器。

> **`bookedUserRewards` 与 `totalPending`**
> * `totalPendingX`：池级已排放未兑付奖励的**保守预留**（主要由 `_updateGlobalX` 增加），不要求精确等于当前所有 `rewards` 字段之和。必须覆盖已记账奖励和未 settle 但用户已可结算的奖励；仍有本金时不得按 `booked` 裁剪预留。
> * `bookedUserRewardsX`：已记入用户 `rewards` 字段、尚未 claim 的合计。
> * 所有合法流程均须满足 **`bookedUserRewardsX ≤ totalPendingX`**，以及 **`badDebtX ≤ totalPendingX`**；差额 `orphanX = totalPendingX - bookedUserRewardsX` 包含尚未settle的用户债权，不能直接认定无人有权领取（停机finalize时仅在无剩余质押本金时并入residual；deadlock bypass后仍有质押者时保留在 `totalPending` 供后续settle/claim，见 **§7.4**）。
> * 若 `bookedUserRewardsX > totalPendingX`，实现 **revert** `BookedRewardsExceedPending()`。
> * `badDebtX <= totalPendingX` 必须在**每个财务入口的终末覆盖检查**中显式校验（不限于 `forceClaimAll`）；违反时 revert（可复用 `InvariantViolation` 或新增 `DebtExceedsPending()`）。

> **⚠️ 实现警告（Critical）**：
> 开发者在实现对应的 `_updateGlobalX()` 函数时，**切勿将逻辑碎片化**。必须以 **§4.1** 中提供的统一代码块为准（包含提前 return 防除零、坏账映射等），以保证时序的安全性和会计一致性。

### 3.3 用户账本映射

| 映射名 | 类型 | 含义 |
| --- | --- | --- |
| `userStakedA / userStakedB[user]` | mapping(address => uint256) | 用户本金余额 |
| `rewardsA / rewardsB[user]` | mapping(address => uint256) | 已确权未领收益 |
| `userRewardPaidA / userRewardPaidB[user]` | mapping(address => uint256) | 收益指数快照，与acc统一使用REWARD_PRECISION尺度 |
| `unlockTimeB[user]` | mapping(address => uint256) | **仅 Pool B**：滚动解锁截止时间（Pool A 无此字段） |
| `stakeTimestampB[user]` | mapping(address => uint256) | **仅 Pool B**：WADP 时间加权持仓起点（Pool A 无此字段） |
| `lastClaimTime[user]` | mapping(address => uint256) | 上次成功Claim/Compound/ForceClaim时间；零支付回滚不得消耗冷却 |

> **WADP (时间加权平均) 机制（核心防套利设计）**
> 严禁在每次追加质押（Stake/Compound）时将 `stakeTimestamp` 粗暴重置为 `block.timestamp`，否则将严重惩罚长期持有者的复投行为。必须按资金量进行时间加权：
> **WADP 公式**：
> 
> $$T_{cap} = \max(T_{old},\ Now - FEE\_TIER\_2)$$
> $$T_{new} = \left\lceil\frac{(Staked_{old} \times T_{cap}) + (Amount_{new} \times Now)}{Staked_{old} + Amount_{new}}\right\rceil$$
>
> 先封顶：旧持有期最多按 180 天计（`FEE_TIER_2`），再加权平均。例：100 枚已持有 200 天，追加 100 枚 → 旧持有期封顶为 180 天 → 加权后持有 90 天，还需 90 天进入零费档。
> 
> 实现见 **`DualPoolUserModule._updateWADP`**（OpenZeppelin `Math.Rounding.Ceil`），详见 **§4.4**。

> **实现形态（允许但需固定）**：`userStakedA/B`、`rewardsA/B`、`userRewardPaidA/B` 可用 `UserInfo` struct（`staked` / `rewards` / `rewardPaid`）聚合到 `userInfoA` / `userInfoB` 映射中；字段顺序同样在首次部署后冻结。

### 3.4 费率与边界配置

| 变量名 | 类型 | 含义 | 默认值 / 约束 |
| --- | --- | --- | --- |
| `lockDuration` | uint256 | 基础锁定期 | 7 days（>0，Max 90 days） |
| `penaltyFeeBP` | uint256 | **Pool B** Early Exit 罚金（BP） | 1000（Max 2000） |
| `withdrawFeeBP` | uint256 | 短期到期手续费（BP） | 100（Max 500） |
| `midTermFeeBP` | uint256 | 中期到期手续费（BP） | 50（Max 500） |
| `minStakeAmountA / B` | uint256 | 最小质押量 | 防粉尘攻击 |
| `maxTVLCapA / B` | uint256 | TVL 上限 | 0=无限 |
| `claimCooldown` | uint256 | Claim/Compound 冷却 | 24h（即 `CLAIM_COOLDOWN`，不可调） |
| `maxTransferFeeBP` | uint256 | 出入账FOT损耗容忍阈值 | 默认1000；范围0～BASIS_POINTS，0要求无损，不是跳过检查；不支持sender额外扣税 |
| `feeRecipient` | address | Pool B 提现手续费接收地址（`unclaimedFeesB` → `claimFees`） | 显式配置国库，非零且非Core；后续Admin变更≥48h Timelock，不得默认遗留部署钱包 |
| `minEarlyExitAmountB` | uint256 | **仅 Pool B**：最小提前退出量 | 用于业务风控；罚金采用向上取整，任意正数金额均产生 ≥1 wei 罚金 |

> **Pool B 罚金与奖励路由**
> * Early Exit 本金罚金 → `poolB.availableRewards`；**奖励保留**，由用户通过 `claimB` 领取。
> * 锁定期后的 tiered 提现手续费 → `unclaimedFeesB`，由治理 `claimFees` 扫至 `feeRecipient`。
> * Emergency 退出：奖励保留在账本，不再没收（v1.2 设计决策 #3）。

> **罚金向上取整**：自 v1.1.18 起，罚金与手续费均采用 `Math.Rounding.Ceil` 计算。任意正数提现金额均产生 ≥1 wei 手续费/罚金，不再需要 `minEarlyExitAmountB` 与 `penaltyFeeBP` 的联动校验。极小额提现（如 1 wei）可能导致 `fee == amount`，用户实收为 0，前端应提示。 
> 

---

## 4. 核心数学公式

### 4.1 全局收益累积指数：统一实现规范 (The Engine)

#### 4.1.1 唯一有效计息时钟与完整 catch-up

本版保留“暂停停奖、恢复补时”的设计。所有全局计提、剩余窗口、过期判断和重锚必须使用同一时钟：

```solidity
function _effectiveTime() internal view returns (uint256) {
    if (emergencyMode || shutdownMode) return terminalRewardTime;
    return paused ? pausedAt : block.timestamp;
}
// targetX = min(_effectiveTime(), periodFinishX)
```

> **状态不变量（强制）**：`paused == true ⇒ pausedAt != 0`。任何把 `paused` 置为 true 的内部路径（当前为 `pause()` 与 `enableEmergencyMode()`）必须同步写入 `pausedAt`；禁止在其他位置单独调用 `_pause()`。实现应在 `_effectiveTime()` 或 `unpause()` 的 `_restorePoolClock` 前加入防御性断言，避免 `pausedAt == 0` 导致时钟归零、`periodFinish` 被平移数十年。

`terminalRewardTime` 在首次进入 Emergency 时设为 `paused ? pausedAt : block.timestamp`，Shutdown沿用该冻结点；两种终态均不可恢复排放或平移该截止点。

`MAX_DELTA_TIME = 30 days` 仅限制**单个计算分片**，不表示一次业务调用只能结算30天。`_updateGlobalX()` 必须在改变份额、预算、排期或清算资金前完整推进至 `targetX`，活跃但闲置超过30天的周期同样适用。防御开关及Shutdown激活按§7先记录冻结状态，不依赖计提成功；之后的金融路径仍须完整结算。

```solidity
uint256 constant MAX_CATCHUP_ITERATIONS = 50;

function _advanceGlobalX(bool requireComplete) internal {
    uint256 target = Math.min(_effectiveTime(), periodFinishX);
    uint256 iterations;
    while (lastUpdateTimeX < target && iterations < MAX_CATCHUP_ITERATIONS) {
        _accrueSliceX(target);
        ++iterations;
    }
    if (requireComplete) {
        require(lastUpdateTimeX >= target, "CATCH_UP_INCOMPLETE");
    }
}

function _updateGlobalX() internal {
    _advanceGlobalX(true);
}
```

循环不能完整推进时，业务调用必须回滚，禁止继续修改份额。另提供不要求单次完成的公开 `crankCatchUpPool(Pool)` 分批推进，保留已完成进度并发出事件；`PoolCatchUpCranked.complete` 定义为本次调用结束后 `lastUpdateTimeX >= target`，为 false 时调用方应再次调用。该公开入口在 Normal、Paused、Emergency、Shutdown 均可达，仅推进至各状态允许的冻结点，不转账、不改变份额，且**不得调用 `_assertInvariantB`**；不得依赖已失衡的物理覆盖断言而阻断合法计提。Operator / Admin 权限、锁仓判断、冷却、Timelock 等仍使用真实 `block.timestamp`，不得把奖励时钟用于这些等待期限。

#### 4.1.2 单个分片的负债、坏账与取整

**保留 v1.1 的完整排放确权语义**：非空池按 `deltaReward = rate × deltaTime` 增长奖励指数。预算不足须登记未出资缺口，同时完整预留相应债权；不能把指数改成只按实收预算增长，却仍称用户已获得完整排放债权。

```solidity
function _accrueSliceX(uint256 target) internal {
    if (target <= lastUpdateTimeX) return; // 先防止负时间差
    if (totalStakedX == 0) {
        lastUpdateTimeX = target;
        return; // 空池不消耗预算、不确权奖励
    }
    require(totalStakedX <= MAX_REWARD_SHARES_X, "REWARD_SHARE_LIMIT");

    uint256 deltaTime = Math.min(target - lastUpdateTimeX, MAX_DELTA_TIME);
    uint256 deltaReward = rewardRateX * deltaTime;
    uint256 deltaAcc = Math.mulDiv(deltaReward, REWARD_PRECISION, totalStakedX);
    uint256 oldAvailable = availableRewardsX;

    if (oldAvailable >= deltaReward) {
        // Q=REWARD_PRECISION，S<=Q，因此向上预留恰等于完整deltaReward。
        uint256 pendingDelta = Math.mulDiv(
            totalStakedX, deltaAcc, REWARD_PRECISION, Math.Rounding.Ceil
        );
        // 可等价直接pending += deltaReward；合法输入下取整余数留在 pending（orphan）。
        availableRewardsX = oldAvailable - deltaReward;
        totalPendingX += pendingDelta;
    } else {
        // 未获资金支持的奖励不得转成可用预算。
        uint256 shortfall = deltaReward - oldAvailable;
        availableRewardsX = 0;
        totalPendingX += deltaReward;
        badDebtX += shortfall;
        emit InsufficientBudget(Pool.X, shortfall, block.timestamp);
    }

    accRewardPerTokenX += deltaAcc;
    lastUpdateTimeX += deltaTime;
}
```

以上为规范伪代码，实际实现可以使用结构体/链接库，但必须保持相同的债权及资金含义。数值运算沿用checked arithmetic与完整精度 `Math.mulDiv`；每份新排期须满足§4.5的整窗表示空间检查，覆盖最小残余本金仅1原始单位的情形，不能只按开期时的TVL估算溢出风险。

**取整与守恒要求：**

- 足额分支：令 `Q = REWARD_PRECISION`、`D = deltaReward`、`0 < S = totalStaked <= Q`、`q = floor(D × Q / S)`。有 `0 <= D×Q−S×q < S <= Q`，因此指数阶段少分配金额 `D−S×q/Q < 1 weiB`，而 `pendingDelta = ceil(S×q/Q) = D`。预算减少额等于完整pending增加额，不逐片释放这部分资金；差额作为 `orphan pending` 留在 `totalPendingX`。
- 禁止使用 `floor(S×q/Q)` 作为每步pending预留，也禁止为减少预留而把误差回灌预算。用户可能跨多个分片后一次结算，累计合法债权必须由pending覆盖。
- 不足分支：`pending += D`、`badDebt += D - oldAvailable`。调整后不变量两侧等额增长；补款仅增加实收余额、减少 badDebt，不能重复增加 pending。
- 采用绝对误差验收：每个实际推进正整数秒的计提分片，指数截断少分配金额严格小于1 weiB。N个分片累计严格小于N weiB，即使其他账户反复改变份额也成立；用户自己的每次settle另有不足1 weiB的向下取整。零时间调用不产生新分片，单个最多365天的奖励窗口最多31,536,000个正时间分片，指数阶段累计误差严格小于31,536,000 weiB（3.1536e-11 B）。微额奖励的相对误差可能较大，不承诺所有金额都零误差或所有调用频率严格等价。
- 本版不跨份额变化累计分子余数，不把旧区间尾数分给新入场者；新用户继续以入场前已固化的acc作快照。精度提高、份额硬上限和完整pending预留必须共同实现，不能仅改常量或仅限制公开crank频率。
- 本版（全新部署）不存在 `dust` 字段；指数取整差额只体现为 `totalPendingX - bookedUserRewardsX` 的 orphan pending，按§7.4保护和处理。
- 本规则适用于全新部署；不涉及旧 `PRECISION=1e18` 尺度迁移。若未来存在历史状态（非本项目范围），必须另行证明并执行尺度转换，不能清零快照、裁减用户奖励或假设替换模块已完成迁移；少记pending或 `booked>pending` 同样须先对账。

完整 catch-up 后才可执行 §4.5 重锚。时间推进只增加实际计入的分片，禁止在仍有未结算历史时把锚点直接设置为当前时间。

### 4.2 用户奖励结算 _settleUserX(user)

**状态更新顺序强制约束（High · 必须）**

所有修改 `userStakedX / totalStakedX` 的入口函数，在权限与状态前置守卫通过后，必须按以下资金时序执行，禁止先改本金再结算历史奖励：

```text
①  _updateGlobalX()          // 完整 catch-up 至 min(effectiveTime, periodFinishX)
②  _settleUserX(user)        // 用旧本金快照计算历史收益，写入 rewardsX[user]
③  [所有 require 校验]       // 参数、余额、状态机检查
④  更新快照                  // userRewardPaidX[user] = accRewardPerTokenX (Fail-safe)
⑤  修改本金账本              // userStakedX += / -= ; totalStakedX += / -=
⑥  执行外部转账              // ERC20 safeTransfer / safeTransferFrom
⑦  校验本金及奖励账本覆盖      // 终末检查；明确降级路径仅记录原有B缺口，不新增缺口

```

> **入账顺序例外**：FOT入账在完成①②和必要校验后，须先按§4.6转入并测量实收，再更新⑤的本金账本；全程受共享`nonReentrant`保护。外部调用不能绕过Core与模块的身份、状态和资产行为校验。

> **禁止行为**：绝不允许先修改本金（步骤⑤），再调用 `_settleUserX(user)`。否则新本金将无端参与历史奖励的瓜分，导致“无中生有”的双重奖励攻击。

**_settleUserX 内部实现**

```solidity
function _settleUserX(address user) internal {
    // 已完整推进至本次交易统一有效计息时间，按旧本金结算
    uint256 earned = Math.mulDiv(
        userStakedX[user],
        accRewardPerTokenX - userRewardPaidX[user],
        REWARD_PRECISION
    );
    if (earned > 0) {
        // 仅修改个人账本，严禁再累加全局 totalPendingX 造成复算
        rewardsX[user] += earned;
        // booked 与 rewards 必须同步；该递增只能发生在这里
        bookedUserRewardsX += earned;
    }
    // 所有入口都在 settle 内固化快照，earned == 0 时也必须更新。
    userRewardPaidX[user] = accRewardPerTokenX;
}

```

> **`bookedUserRewardsX` 同步约束（强制）**：`bookedUserRewardsX` 的**递增只能发生在 `_settleUserX` 内部**。任何调用方（claim / withdraw / compound / emergency / forceClaimAll）不得在外部自行执行 `booked += earned`，否则会重复记账或漏记。`bookedUserRewardsX` 的递减只发生在实际支付（claim / forceClaimAll / compound）路径，与 `rewardsX[user]` 同步扣减。

> **实现与验收边界**：外层 Fail-safe 可以重复写入相同快照，但不能依赖各入口自行补写。组件/ABI需与代码核对，安全行为须满足本PRD及回归测试；现有实现不能反向覆盖本规范。

`earned`、`pendingReward`等预览须使用同一REWARD_PRECISION、取整和catch-up规则；ABI/索引器明确新指数尺度。WADP加权时间、TokenA原始本金、TokenB的18位币值和现有费率计算不因奖励指数尺度变化而改变。

### 4.3 Rolling Lock 算法 (大值覆盖法)

每次操作（Stake/Compound）仅允许维持或向后推延解锁时间，绝对禁止缩短：

```solidity
function _updateRollingLock(uint256 oldUnlockTime, uint256 lockDuration) internal view returns (uint256) {
    uint256 newUnlockFromNow = block.timestamp + lockDuration;
    return oldUnlockTime > newUnlockFromNow ? oldUnlockTime : newUnlockFromNow;
}

```

*注：`lockDuration` 变量的治理修改仅对未来的操作生效，对已存在的 `unlockTime` 不具有追溯力。*

### 4.4 WADP 时间加权平均算法（核心防套利）

**设计边界声明：WADP 与 Rolling Lock 的刻意脱钩**

* **Rolling Lock (`unlockTime`)**：防止资金外逃。采用大值覆盖，追加质押必须全额重新锁定 lockDuration。
* **WADP (`stakeTimestamp`)**：防止费率套利。采用加权平滑，追加质押的提现费率进度按资金比例部分倒退。在 `CompoundB` 发生时，解锁期被强制重置，但费率仅受微弱惩罚（Fee ladder != Lock duration）。

**旧起点封顶（强制）**：在调用 WADP 公式前，若 `oldTimestamp` 距今已超过 `FEE_TIER_2`（180 天），则将其封顶为 `block.timestamp - FEE_TIER_2`。超过最高费率档的资历不能转移给新资金。

```solidity
function _updateWADP(
    uint256 oldStaked,
    uint256 oldTimestamp,
    uint256 addedAmount
) internal view returns (uint256) {
    if (oldStaked == 0) return block.timestamp;
    if (addedAmount == 0) return oldTimestamp;

    require(oldTimestamp <= block.timestamp, "INVALID_STAKE_TIMESTAMP");

    // 旧起点封顶：超过 FEE_TIER_2 的资历不能转移
    uint256 cappedTimestamp = oldTimestamp;
    if (block.timestamp - oldTimestamp > FEE_TIER_2) {
        cappedTimestamp = block.timestamp - FEE_TIER_2;
    }

    // 与原向上取整加权平均等价，避免预先计算金额×绝对时间戳。
    return cappedTimestamp + Math.mulDiv(
        addedAmount, block.timestamp - cappedTimestamp,
        oldStaked + addedAmount, Math.Rounding.Ceil
    );
}

```

> **设计意图**：超过最高费率档（180 天）的持仓资历代表"零手续费特权"。若允许通过追加资金将该资历完全转移给新资金，则老用户可无限庇护新资金免手续费，形成套利漏洞。封顶后，新资金最多获得 180 天的资历权重，仍需再持有一段时间才能进入零费档。

> **已知取舍（部分庇护）**：封顶仅按总量加权，不按资金来源分别记账。一笔持有 200 天的 100 TKB 追加 100 TKB 后：旧起点封顶为 180 天前，再与新资金平均，**新起点约为 90 天前**（持有 90 天），**还需再等 90 天**（而非 10 天）才能进入零费档。新资金仍获得了"部分庇护"（最多需 90 天而非 180 天），但无法完全继承超长资历。精确方案（按笔记账）因存储无上限而不采用；需要严格区分的用户可以用另一个地址单独开仓。前端应在追加质押前提示资历封顶的影响。

> **数值边界**：`oldStaked + addedAmount` 及最终结果仍使用checked arithmetic并验证参数范围；`mulDiv`避免中间乘积溢出，不代表任意输入均可表示。

> **舍入方向（实现约束）**：WADP 必须使用 **Ceil**（`_updateWADP`）。Floor 会使 `stakeTimestampB` 偏旧、`holdingDuration = now - stakeTimestampB` 偏大，有利于用户、不利于协议费率阶梯。

### 4.5 奖励窗口重锚（活跃 / 过期 / 微排放）

所有重锚先按 §4.1 完整结算旧排期，再使用 `T = _effectiveTime()`。`remainingTime = max(periodFinishX - T, 0)`。**优先级 1/3 建立或重设窗口时**统一设置 `lastUpdateTimeX = T`、`periodFinishX = T + duration`；**优先级 2（活跃窗正速率）不修改 `periodFinishX` 与 `lastUpdateTimeX`**，只更新 `rewardRateX`。不得在暂停中用真实时间替换 `T`。

`reanchorRewardsX` **忽略** `rewardDurationX`（该默认值仅供 `scheduleRewardsX(0)` 使用）；它不接收时长参数，时长由下方分支算法唯一确定。实现不得复用 `scheduleRewardsX` 中读取默认时长的路径。

仅允许经 **≥48h Timelock** 的治理 `scheduleRewardsA/B`、`reanchorRewardsA/B` 或取消排期入口修改周期。首笔 `stakeA/stakeB`、复投进入空B池、普通注资、罚金回流、`rebalanceBudgets` 调入及 `resolveBadDebt` 剩余款均不隐式重排；Operator不能通过上述路径改变已注入预算的发放速度。空池不消耗预算，新用户只按原速率参加剩余窗口；窗口过期后等待治理重锚。

| 优先级 | 条件 | 行为 |
| --- | --- | --- |
| 0 | 目标池 `availableRewards == 0` | 回滚 `NoRewardBudget`（不重锚、不开启零预算排期，**不得静默成功**） |
| 1 | `remainingTime > 0` 且 `rawRate = availableRewards / remainingTime == 0` | **微排放**：`rate = 1 wei/秒`、`duration = availableRewards`，按 `T` 重设 `lastUpdateTimeX = T`、`periodFinishX = T + duration`，保证不超预算。窗口结束时间可能**早于**原 `periodFinish` |
| 2 | `remainingTime > 0` 且 `rawRate > 0` | `rate = min(rawRate, MAX_REWARD_RATE_X)`；**保留原 `periodFinishX` 与 `lastUpdateTimeX`**，只写 `rewardRateX`；clamp 产生的 leftover 留在 `availableRewardsX` |
| 3 | `remainingTime == 0` 且 `availableRewards > 0` | 按下述过期窗算法建立新排期（含微量分支） |

> **分支优先级（强制）**：必须先判定 `rawRate == 0` 再进入正速率分支。严禁写成 `rate = rawRate` 后仅依赖"`rate > 0`"断言回滚——该写法在预算小于剩余秒数时会把合法的小额预算永久拒绝，违背微排放语义。先判零、再 clamp，是唯一允许的求值顺序。

> **活跃窗重锚不改变剩余时长（明确）**：分支 2 的 `duration` 恒等于 `remainingTime`，分支 1 的 `duration` 恒等于 `availableRewards`（且必然小于 `remainingTime`）。治理**不能**通过 `reanchorRewardsX` 延长或主动缩短活跃窗口；需要改变窗口时长或重新选周期时，必须先 `cancelRewardScheduleX` 再 `scheduleRewardsX`（受 §6.2 同 batch 边界约束）。前端与治理 runbook 不得把 `reanchorRewardsX` 描述为"重新排期"。

> **`remainingTime` 上界（归纳）**：`remainingTime <= MAX_REWARD_DURATION` 由以下三条共同保证——`scheduleRewardsX` 的时长上限、unpause 平移不改变剩余长度、重锚微排放只会缩短窗口。因此分支 1/3 产生的 `duration` 亦有界，`rate × duration`、事件字段与 headroom 计算不会出现无界值。

> **微排放单位前提**：过期窗算法中的 `if B < MIN_REWARD_DURATION` 是把 token 数额（wei）与秒数直接比较，仅在 `rate = 1 wei/秒` 时等价（`B wei` 恰可排放 `B` 秒）。不得在改变微排放速率后沿用该比较；若未来引入不同速率，应改为按速率换算后再比较。

**共同排期不变量（强制）：**

```text
0 < rewardRateX <= MAX_REWARD_RATE_X
rewardRateX * (periodFinishX - lastUpdateTimeX) <= availableRewardsX
lastUpdateTimeX == T                  // 优先级 1/3 建立或重设窗口时；优先级 2 由完整 catch-up 保证
```

以上约束适用于新建立的排期及其正常足额计提。若既有或异常排期已经欠预算，仍须按 §4.1 登记完整pending与badDebt，不能用排期预算断言回滚这部分债权结算；建立下一份排期前再恢复上述约束。因cap不能排完的预算、整秒/整除余数留在 `availableRewards`，等待后续治理排期或重锚；不属于已经发出的用户奖励。

**指数表示空间（所有开启/重排入口强制）：** 完整catch-up之后，对最终候选 `rate`、`duration>0` 验证：

```solidity
uint256 headroom = (type(uint256).max - accRewardPerTokenX) / REWARD_PRECISION;
require(rate <= headroom / duration, "REWARD_INDEX_CAPACITY");
```

该检查按未来本金可能降至1原始单位的最坏情况计算，保证整窗累计指数增长不超过 `rate×duration×REWARD_PRECISION`，涵盖中途stake、withdraw、compound及catch-up分片。不能只检查单次乘法或当前TVL；`scheduleRewards`、活跃窗重排、过期/微排放重锚均须在最终候选确定后检查，再写周期。表示空间不足只拒绝新排期，不清零acc/paid，不允许通过重锚重置累计指数；已验证旧窗口仍须可结算、取消及退出。普通fund不改变排期，unpause平移不增加剩余计息秒数，均不消耗新的窗口额度。指数是有限表示范围，额度耗尽后的新排放须另行评审迁移。

**过期窗算法：**

```text
B = availableRewardsX; C = MAX_REWARD_RATE_X
require(B > 0 && C >= 1)
if B < MIN_REWARD_DURATION:       // 数值单位：wei / (1 wei/秒)
    duration = B; rate = 1            // 微排放是治理过期重锚的明确例外
else:
    duration = min(MAX_REWARD_DURATION,
                   max(MIN_REWARD_DURATION, ceilDiv(B, C)))
    rate = min(C, floor(B / duration))
require(rate > 0 && rate * duration <= B)
lastUpdateTimeX = T
periodFinishX = T + duration
rewardRateX = rate
```

**不得**计算 `duration = ceilDiv(B, C)` 后仍无条件保留 `rate = C`；只要不能整除，就会承诺超过预算并制造虚假坏账。必须在最终时长确定后重新向下取整速率。`MIN_REWARD_DURATION` 是主动指定周期的下限；治理重锚中的少量预算微排放可短于此下限，适用于上表活跃窗和过期窗的对应分支，不影响锁仓、冷却或治理期限。

**绝对速率上限：**

$$
MAX\_REWARD\_RATE\_X = \frac{\text{maxTotalSupplyBForRewardRateCap} \times MAX\_APR\_BP}{BASIS\_POINTS \times SECONDS\_PER\_YEAR}
$$

该公式限制每秒TokenB排放量，不能据此声称实际用户APR不超过200%；B池实际本金、A/B计价关系另行影响收益展示。

治理重锚超过速率上限时clamp并保留余额；显式指定时长的治理排期仍可因超cap回滚。区分理由：`scheduleRewardsX` 的时长由治理填写，超cap回滚能提示治理改参数；`reanchorRewardsX` 不接收参数、速率由链上状态推算，回滚会让该入口在最需要时不可用，故改为clamp。**大预算排期**：当 `availableRewardsX > MAX_REWARD_RATE_X × MAX_REWARD_DURATION` 时，任何时长的 `scheduleRewardsX` 都必然回滚 `InvalidRate`，应在无活跃窗口时使用 `reanchorRewardsX`（按过期窗算法取 `MAX_REWARD_DURATION`、速率取cap，余额留待下一期）。新速率仅以完整结算后的`availableRewards`为资金基数，旧周期leftover已包含其中，不得再相加；注资与排期接口按§6.2分离。

> **事件区分（强制）**：`reanchorRewardsX` 不得复用 `RewardScheduled`。必须发出 `RewardReanchored(Pool indexed pool, bool wasActive, uint256 duration, uint256 newRate, uint256 time, uint256 periodFinish)`，其中 `wasActive = remainingTime > 0`，使索引器与监控能区分"新建排期"与"重锚"，并单独统计降速与结束时间前移。`scheduleRewardsX` 继续使用 `RewardScheduled`，两者不得混用。

> **截断信号（强制）**：优先级 2 或 3 中，若截断前速率（分支 2 为 `rawRate`，分支 3 为 `floor(B / duration)`）大于 `MAX_REWARD_RATE_X`，须在 `RewardReanchored` 之后额外发出 `RewardRateCapped(Pool indexed pool, uint256 requestedRate, uint256 appliedRate, uint256 carriedOver)`，其中 `carriedOver = availableRewardsX − appliedRate × duration`，表示留在预算中、本窗口不发放的数额。微排放分支不发出。索引器、前端与监控不得假设重锚后预算会在本窗口内全部发放。由测试 `testReanchorCapsLargeBudgetAndEmitsRewardRateCapped`、`testReanchorActiveWindowClampEmitsRewardRateCapped`、`testReanchorWithinCapDoesNotEmitRewardRateCapped` 验证。

### 4.6 FOT（Fee-On-Transfer）税费承担原则

本协议对 FOT 类 ERC20 采用**对称、由用户承担**的税费模型：池子金库不为用户补贴链上转账税，避免不可持续的隐性补贴与账本/物理余额长期偏离。

| 方向 | 行为 | 账本语义 |
| --- | --- | --- |
| **入账**（`stakeA` / `stakeB` / `fundRewards*` / 兼容`notifyRewardAmount*(amount,0)` / `resolveBadDebt`） | 分别测量付款人与合约余额；付款人实际扣款必须等于请求`amount`，合约实收`received`不得超过`amount`；若隐含税率超过 `maxTransferFeeBP` 则回滚 | `user.staked`、`availableRewards`、坏账清偿等按 **实收 net** 记账 |
| **出账**（`claimA` / `claimB` / `withdrawA` / `withdrawB` / `forceClaimAll` / `emergencyWithdraw*` / `claimFees` / `recoverToken` / `forceShutdownFinalize`） | 按账面 **gross** 调用 `DualPoolRewardEngine._transferGross`；**不 gross-up**；转出后要求金库实际扣款恰为gross，并校验收款方 implied fee ≤ `maxTransferFeeBP` | `user.rewards`、提现 `netAmount`、治理 sweep 等为合约转出额；钱包实收可能更低 |

**转账校验（必须）**：入账要求`payerBefore - payerAfter == amount`、`0 < received <= amount`；非零gross出账要求`vaultBefore - vaultAfter == gross`、`0 < netReceived <= gross`。sender额外扣税、rebase/reflection等不符合该模型的资产拒绝。损耗上限比较使用完整精度`Math.mulDiv(..., Math.Rounding.Ceil)`，例如`received >= ceil(amount × (BASIS_POINTS-maxTransferFeeBP)/BASIS_POINTS)`，不得先用可能溢出的普通乘法比较。保留原`0 <= maxTransferFeeBP <= 10000`配置范围；0必须严格无损，10000仍受本金/实收非零及上述sender扣款规则约束，不等于取消安全校验。

**零 gross 跳过规则（强制）**：`_transferGross` 要求 `gross > 0`，调用方负责在 `gross == 0` 时跳过转账调用。Pool B 手续费/罚金采用向上取整（`Math.Rounding.Ceil`），极小额提现可能产生 `fee == amount` 即 `net == 0` 的情形，此时跳过转账避免无意义的零额转账开销。收款方不得为 Core。

**预览公式**：合约不提供链上预览函数；前端/链下按 `walletMin = ceil(gross × (BASIS_POINTS − maxTransferFeeBP) / BASIS_POINTS)` 计算钱包最低实收，与 `_transferGross` 的出账校验使用同一公式。

**前端要求（产品）**

* 当 `maxTransferFeeBP > 0` 时，Claim / Withdraw 预览须区分：
  * **合约转出额**（链上 `rewards` 或扣费后本金净额）；
  * **预计钱包到手**（按 `maxTransferFeeBP` 上限估算，非保证值；实际以 Token 合约税率为准）。
* 标准 ERC20 生产部署可将 `maxTransferFeeBP` 设为 **0**（出入账均要求无损转账，`received == gross`；若 Token 事后加税则相关路径 `ExcessiveTransferFee` 回滚）。
* 若 TokenB 可能为 FOT，应部署非零 cap（如默认 `1000` = 10%）并配合前端 FOT 提示。

**合理性说明（设计取舍）**

* FOT 税是 Token 合约属性，任意钱包间转账均可能扣税；由协议池子补贴会使金库持续失血且难以审计。
* 入账已按实收 net 记账，出账由用户承担转出税在语义上**对称、可预期**。
* 行业常见做法为披露税率 + 前端估算到手；本协议以 `maxTransferFeeBP` 提供链上封顶保护，拒绝超出容忍度的恶意高税 Token。

> **非 FOT 费用**：Pool B 的 `withdrawFeeBP` / `midTermFeeBP` / `penaltyFeeBP` 等**协议费**仍按 PRD 既有流向表处理（留池或记入 `unclaimedFeesB`），与 FOT 链上转账税无关。

---

## 5. 详细功能需求

### 5.1 StakeA（质押 TokenA）/ StakeB（质押 TokenB）

**前置条件**

```solidity
require(!paused && !emergencyMode && !shutdownMode, "WRONG_STATE");
require(amount > 0, "ZERO_AMOUNT"); // minStake在实收后检验
// 移除旧版的粗暴 Cap 检查，移至后方处理真实入账

```

**执行步骤（严格顺序）**

1. `_updateGlobalX()` 完整 catch-up 后 `_settleUserX(user)` — 使用旧本金固化历史收益。
2. 保持旧份额与快照，空池/非空池均不由用户入场触发排期变更。
3. FOT 净入账防御与 Cap 检查：
```solidity
uint256 balBefore = stakingTokenX.balanceOf(address(this));
uint256 payerBefore = stakingTokenX.balanceOf(user);
stakingTokenX.safeTransferFrom(user, address(this), amount); // Core传入的真实用户
uint256 received = stakingTokenX.balanceOf(address(this)) - balBefore;
require(payerBefore - stakingTokenX.balanceOf(user) == amount, "SENDER_DEBIT_MISMATCH");
require(received > 0, "ZERO_RECEIVED");

// 【安全基线】按配置税费上限和实收金额校验，不硬编码10%上限
require(received <= amount, "UNEXPECTED_RECEIVED");
require(received >= Math.mulDiv(amount, BASIS_POINTS - maxTransferFeeBP,
    BASIS_POINTS, Math.Rounding.Ceil), "EXCESSIVE_FEE");
require(received >= minStakeAmountX, "BELOW_MIN_STAKE");
require(totalStakedX <= MAX_REWARD_SHARES_X, "REWARD_SHARE_LIMIT");
require(received <= MAX_REWARD_SHARES_X - totalStakedX, "REWARD_SHARE_LIMIT");

// 【核心修复】必须使用真实入账金额 received 进行 Cap 检查，防止 FOT 扣税导致提前爆表
require(maxTVLCapX == 0 || totalStakedX + received <= maxTVLCapX, "CAP_EXCEEDED");

```


4. **WADP 更新（仅B）**：`stakeTimestampB[user] = _updateWADP(userStakedB[user], stakeTimestampB[user], received)`；A不写此字段。
5. **更新快照 (Fail-safe)**：`userRewardPaidX[user] = accRewardPerTokenX`
6. **修改本金**：`userStakedX[user] += received; totalStakedX += received`
7. **Rolling Lock（仅B）**：`unlockTimeB[user] = _updateRollingLock(unlockTimeB[user], lockDuration)`；A无锁。
8. **不触发重锚**：首笔入场、空池入场及过期窗口均不修改rate/finish；按原窗口计提，过期预算等待§4.5治理排期。

9. **终检与事件**：
   - `stakeA`：只校验 TokenA 本金覆盖 `stakingTokenA.balanceOf(address(this)) >= totalStakedA`，**禁止调用 `_assertInvariantB()`**（B 池缺口或 TokenB 查询失败不得阻断 A 入金）。
   - `stakeB`：调用 `_assertInvariantB()`。
   - emit `Staked(...)`。

### 5.2 CompoundB（复投：Pool A/B 奖励 → Pool B 本金）

**完整步骤顺序（Critical · 必须）**

```text
步骤 1：状态与冷却校验
  require(!paused && !emergencyMode && !shutdownMode)
  require(lastClaimTime[user] == 0 || block.timestamp >= lastClaimTime[user] + CLAIM_COOLDOWN)

步骤 2：完整结算与坏账检查（必须在本金变更前）
  _updateGlobalA() // 完整 catch-up
  _updateGlobalB()
  require(badDebtA == 0 && badDebtB == 0, "BAD_DEBT_EXISTS") // 包含本次计提新增坏账

步骤 3：用户收益结算（settle 在本金变更前）
  _settleUserA(user)
  _settleUserB(user)

步骤 4：读取收益并执行前置校验（Check 先于 Effect，遵循 CEI）
  rA = rewardsA[user]; rB = rewardsB[user]
  require(rA + rB > 0)
  require(totalStakedB <= MAX_REWARD_SHARES_B, "REWARD_SHARE_LIMIT")
  require(rA + rB <= MAX_REWARD_SHARES_B - totalStakedB, "REWARD_SHARE_LIMIT")
  // 业务 TVL cap 检查（v1.1.18 新增）
  require(maxTVLCapB == 0 || totalStakedB + rA + rB <= maxTVLCapB, "CAP_EXCEEDED")
  // 必须先校验负债可用性，revert 时无需回滚清零操作
  require(totalPendingA >= rA, "INSUFFICIENT_PENDING_A")
  require(totalPendingB >= rB, "INSUFFICIENT_PENDING_B")
  // 单用户 rewards 不应超过 booked（异常状态的防御性检查）
  require(bookedUserRewardsA >= rA, "INSUFFICIENT_BOOKED_A")
  require(bookedUserRewardsB >= rB, "INSUFFICIENT_BOOKED_B")
  // compoundB 豁免 minClaimAmount：无现金流出、无 dust 攻击面；
  // 该门槛仅用于 claimA/claimB/forceClaimAll 的现金支付路径。

步骤 5：清零收益（Effect：校验通过后再清零，与合约实现一致）
  rewardsA[user] = 0; rewardsB[user] = 0

步骤 6：核销负债（effects 先于 transfer）
  totalPendingA -= rA
  totalPendingB -= rB
  bookedUserRewardsA -= rA     // 与 rewards 清零、pending 扣减同步
  bookedUserRewardsB -= rB

步骤 7：更新 rewardDebt 快照 (Fail-safe 强拦截)
  // 【核心修复】必须在增加本金前更新 A/B 两池快照！
  // 防止如果未来 _settleUserX 逻辑变更，导致新复投的本金错误地瓜分历史产生的奖励。
  userRewardPaidA[user] = accRewardPerTokenA 
  userRewardPaidB[user] = accRewardPerTokenB 

步骤 8：结转本金
  // 说明：复投仅豁免 minStakeAmountB（无外部转账、无 dust 攻击面）。
  // 业务 TVL cap 与 MAX_REWARD_SHARES_B 不可豁免，已在步骤 4 校验，超限整笔回滚并保留原奖励。
  userStakedB_before = userStakedB[user]
  userStakedB[user] += (rA + rB)
  totalStakedB += (rA + rB)

步骤 9：Rolling Lock B 与 WADP 更新（A池时间严禁修改）
  unlockTimeB[user] = _updateRollingLock(unlockTimeB[user], lockDuration)
  stakeTimestampB[user] = _updateWADP(userStakedB_before, stakeTimestampB[user], rA + rB)

步骤 10：保持B池排期不变 + 负债转本金的守恒说明
  // 复投只将已确权奖励转为本金，不因空池/过期/预算存在而隐式重排。
  // 守恒：pendingA/pendingB 各减 rA/rB，totalStakedB 增加 rA+rB，两者等额；
  //       availableRewards 不参与，balance 不变，因此不变量两侧不变。

步骤 11：更新冷却与终检
  lastClaimTime[user] = block.timestamp
  _assertInvariantB()
  emit Compounded(user, rA, rB, userStakedB[user], unlockTimeB[user])

```

### 5.3 WithdrawA / WithdrawB（提款）

> **极小额提现提示**：Pool B 手续费与罚金采用向上取整（`Math.Rounding.Ceil`）。当提现金额极小（如 1 wei）时，手续费可能等于本金，导致**用户实收为 0**。前端应在预览中提醒用户：金额过小时可能无法收到代币。

#### 5.3.1 WithdrawA 状态检查

与业务决策一致：**Pool A 正常提款无锁、无本金手续费**（合约侧无 `unlockTimeA` / `minEarlyExitAmountA` 等状态）。示意代码仅反映 `withdrawA` 实际守卫逻辑：

```solidity
// 完整状态机检查，顺序不可交换（与实现一致：先 Emergency 后 Paused，Emergency 给出更精确的错误类型）
require(!emergencyMode || shutdownMode, "EMERGENCY_MODE: use emergencyWithdraw");
require(shutdownMode || !paused || block.timestamp >= pausedAt + MAX_PAUSE_DURATION, "PAUSED"); // §7.2 规范表
require(amount > 0 && amount <= userStakedA[user], "INVALID_AMOUNT");

_updateGlobalA();
_settleUserA(user);
// 转出前确认全池A本金覆盖（用扣减前的 totalStakedA），B缺口不阻断足额A本金退出
require(stakingTokenA.balanceOf(address(this)) >= totalStakedA, "PRINCIPAL_DEFICIT_A");

// 扣减本金、更新指数快照后，全额转出 TokenA 本金；fee/penalty 为 0
userStakedA[user] -= amount;
totalStakedA -= amount;
_transferGross(stakingTokenA, user, amount);

// 禁止在本函数末尾调用 _assertInvariantB()：B 池缺口或 TokenB 查询失败不得阻断 A 退本。
// 只依赖上面的 TokenA 本金覆盖检查。

```

#### 5.3.2 Early Exit Pool B (会计闭环)

**分支选择（强制，顺序不可交换）**：

```solidity
if (block.timestamp < unlockTimeB[user]) {
    // Early Exit：走 §5.3.2
} else {
    // Mature：走 §5.3.3 费率阶梯
}
```

- **Shutdown 视为全部解锁**：Shutdown 下 Pool B 提前退出**不收罚金**、到期退出**不收手续费**、**不没收奖励**（单调性原则，见 §1.2）。分支判断仍按 `unlockTimeB` 区分 Early / Mature，但费率恒为 0。
- **Emergency（非 Shutdown）禁止 `withdrawB`**，必须走 `emergencyWithdrawB`。
- **全额退出清理**：任一分支在 `userStakedB[user] == 0` 时必须清零 `unlockTimeB[user]` 与 `stakeTimestampB[user]`，避免旧锁/旧 WADP 影响下一次 stake。
- **部分退出的锁与 WADP 语义（明确）**：仅部分退出（`userStakedB[user] > 0`）时，`unlockTimeB[user]` 与 `stakeTimestampB[user]` **均保持不变**：不缩短或重置滚动锁，也不按反向 WADP 重算持仓起点。剩余本金继续沿用原锁期与原始时间加权起点；再次 `stakeB` 时按 §5.1 的 rolling lock 与 WADP 规则延长锁期并重算起点。本约束同时适用于 Early Exit 与 Mature 两个分支。

**Early Exit 奖励保留语义（强制）**：Early Exit 仅对本金收取 `penaltyFeeBP` 罚金，**不没收已确权奖励**。已结算到 `rewardsB[user]` 的奖励仍可通过 `claimB()` 正常领取。

> **理由**：`claimB` 在锁定期内无限制，用户可先 `claimB` 领取全部奖励，再 `withdrawB` 提前退本。若强制在 `withdrawB` 中没收奖励，用户只需多一次调用即可规避，没收条款形同虚设。取消没收可简化逻辑、降低 gas 成本，且不影响协议收益（罚金仍收取）。

**零罚金语义（强制）**：Early Exit 由 `block.timestamp < unlockTimeB[user]` 定义。当 `penaltyFeeBP == 0` 时：

- 本金罚金为 0
- 用户可零成本提前退出本金（奖励仍保留）

> **安全提示**：若治理希望阻止零成本提前退出，应设置 `penaltyFeeBP > 0` 或增大 `lockDuration`，而非依赖奖励没收。

**Shutdown状态守卫**：`withdrawB` 在 Shutdown 下忽略 `paused`，按上述"视为全部解锁"规则执行——费率恒为 0。完整计提使用终态冻结点，退本前须验证全池 B 本金物理覆盖并保护转出后的剩余本金。

```solidity
// 前置状态检查（显式写出，不再用"同上"；先 Emergency 后 Paused）
require(!emergencyMode || shutdownMode, "EMERGENCY_MODE");
require(shutdownMode || !paused() || block.timestamp >= pausedAt + MAX_PAUSE_DURATION, "PAUSED"); // §7.2 规范表
require(amount > 0 && amount <= userStakedB[user], "INVALID_AMOUNT");
require(amount >= minEarlyExitAmountB, "BELOW_MIN_EARLY_EXIT_B");

// 步骤 1：结算 B 池收益（奖励保留在 user.rewardsB，由 claimB 单独兑付）
_updateGlobalB(); _settleUserB(user);

// 步骤 2：罚金计算与路由（留在合约，不对外转账）
uint256 penalty = Math.mulDiv(amount, penaltyFeeBP, BASIS_POINTS, Math.Rounding.Ceil);
availableRewardsB += penalty;

// 步骤 2b：罚金回流不重排；新排期只能由§4.5治理入口建立。

// 步骤 3：强固化债务快照 (Fail-safe)
userRewardPaidB[user] = accRewardPerTokenB;

// 步骤 4：扣减本金与净额转账
uint256 net = amount - penalty;
require(rewardTokenB.balanceOf(address(this)) >= totalStakedB, "PRINCIPAL_DEFICIT_B");
userStakedB[user] -= amount;
totalStakedB -= amount;

// 全额退出时必须清理锁与 WADP 起点，避免旧状态影响下一次 stake
if (userStakedB[user] == 0) {
    unlockTimeB[user] = 0;
    stakeTimestampB[user] = 0;
}

// 步骤 5：执行转账与不变量终检
_transferGross(rewardTokenB, user, net);
require(rewardTokenB.balanceOf(address(this)) >= totalStakedB, "PRINCIPAL_DEFICIT_B_AFTER");
if (shutdownMode) _assertLedgerConsistency(); // 本金优先，奖励缺口不阻断退本（§1.2）
else _assertInvariantB();
emit Withdrawn(user, Pool.B, amount, penalty, true);

```

> **注意**：正常 **`withdrawA` 不产生** Early Exit 本金罚金、也不外转 TokenA 手续费；已确权奖励通过 **`claimA`** 领取。**紧急退出同样不没收奖励**，奖励保留在账本，停机后可领取（v1.2 决策 #3）。

#### 5.3.3 Pool B：Mature Withdraw 费率阶梯（费用留存账本）

**本小节仅描述 Pool B**：`withdrawB` 在**已过锁定期**（非 Early Exit）时，按持仓时长匹配 `withdrawFeeBP` / `midTermFeeBP` / `0`，手续费计入 **`unclaimedFeesB`**（TokenB 留在合约）。**Pool A 无对称逻辑**——`withdrawA` 无费率阶梯、无 `unclaimedFees` 分支。

**Shutdown 费用豁免（强制）**：Shutdown 状态下，Mature 退出同样**不收手续费**（单调性原则）。此时 `currentFeeBP` 恒为 0，`unclaimedFeesB` 不增加，本金全额转出。

```solidity
// 步骤 1：必须先结算全局与个人收益，防止奖励丢失 (Critical)
_updateGlobalB();
_settleUserB(user);

// 步骤 2：持仓时长与费率匹配（仅 B：stakeTimestampB / unlockTimeB）
require(stakeTimestampB[user] > 0 && stakeTimestampB[user] <= block.timestamp, "INVALID_STAKE_TIMESTAMP");
require(amount > 0 && amount <= userStakedB[user], "INVALID_AMOUNT");

uint256 holdingDuration = block.timestamp - stakeTimestampB[user];
uint256 currentFeeBP = holdingDuration < FEE_TIER_1
    ? withdrawFeeBP
    : (holdingDuration < FEE_TIER_2 ? midTermFeeBP : 0);

uint256 fee = Math.mulDiv(amount, currentFeeBP, BASIS_POINTS, Math.Rounding.Ceil);
uint256 net = amount - fee;

// 步骤 3：手续费路由 — TokenB 进入系统账本
if (fee > 0) {
    unclaimedFeesB += fee;
}

// 步骤 4：转出前确认全池 B 本金覆盖（使用扣减前的 totalStakedB）
require(rewardTokenB.balanceOf(address(this)) >= totalStakedB, "PRINCIPAL_DEFICIT_B");

// 步骤 5：强固化快照并在后扣减本金 (Fail-safe)
userRewardPaidB[user] = accRewardPerTokenB;
userStakedB[user] -= amount;
totalStakedB -= amount;

// 全额退出时必须清理锁与 WADP 起点，避免旧状态影响下一次 stake
if (userStakedB[user] == 0) {
    unlockTimeB[user] = 0;
    stakeTimestampB[user] = 0;
}

// 步骤 6：执行转账与终检
_transferGross(rewardTokenB, user, net);
require(rewardTokenB.balanceOf(address(this)) >= totalStakedB, "PRINCIPAL_DEFICIT_B_AFTER");
_assertInvariantB();
emit Withdrawn(user,  Pool.B, amount, fee, false);

```

### 5.4 claimA / claimB 与 forceClaimAll

**分池领取 `claimA()` / `claimB()`（刚性兑付）**

两函数共享 `lastClaimTime` 与 `claimCooldown`（首次成功 claim/compound/forceClaim 后生效）。各自只结算并支付对应池的 `rewards`（均为 TokenB）。

```solidity
require(!emergencyMode || shutdownMode, "EMERGENCY_MODE");
// 暂停满 MAX_PAUSE_DURATION（72h，>=）起 与提现一同放开
require(shutdownMode || !paused || block.timestamp >= pausedAt + MAX_PAUSE_DURATION, "PAUSED");
require(lastClaimTime[msg.sender] == 0 ||
    block.timestamp >= lastClaimTime[msg.sender] + CLAIM_COOLDOWN, "COOLDOWN");

// 【强制】跨池 badDebt 检查要求两池都已完整计提；settle 只针对目标池。
// 这与 §10.2 "claim 结算对应池" 不冲突：对应池指 settle 目标，计提更新需要两池。
_updateGlobalA();
_updateGlobalB();
_settleUserX(msg.sender);

require(badDebtA == 0 && badDebtB == 0, "BAD_DEBT_EXISTS"); // 任一池坏账则两池标准 claim 均阻断

uint256 reward = rewardsX[msg.sender];
require(reward > 0, "NOTHING_TO_CLAIM");
// Shutdown 与暂停超时（72h）下豁免最小领取额；其他状态严格校验。
// 存在 badDebt 时本入口已被上面的 badDebt 守卫阻断，不属于此分支。
if (!shutdownMode && !pauseExpired) {
    require(reward >= minClaimAmount, "BELOW_MIN_CLAIM");
}

// 异常状态下的账本下溢守卫（正常流程不会触发）
require(totalPendingX >= reward, "INSUFFICIENT_PENDING");
require(bookedUserRewardsX >= reward, "INSUFFICIENT_BOOKED");

// 足额物理覆盖检查通过后，先改账本再转账（CEI）
rewardsX[msg.sender] = 0;
totalPendingX -= reward;
bookedUserRewardsX -= reward;
lastClaimTime[msg.sender] = block.timestamp;

_transferGross(rewardTokenB, msg.sender, reward);
_assertInvariantB();   // 此时两池 badDebt 已确认为 0

uint256 paidA = X == Pool.A ? reward : 0;
uint256 paidB = X == Pool.B ? reward : 0;
emit Claimed(msg.sender, paidA, paidB, block.timestamp);

```

> **为什么 `claimA/claimB` 要更新两池**：`badDebtA == 0 && badDebtB == 0` 是跨池守卫。若只更新目标池，另一池的 `badDebt` 可能是旧值，导致"看起来没坏账、实际有"时错误放行领取。
>
> **代价**：单池 claim 的 gas 会包含另一池的 catch-up。这是正确性优先于 gas 的取舍。若未来要优化，只能改为"只检查目标池 badDebt"，不能保留跨池检查却只更新单池。
>
> **跨池风险联动（强制披露）**：任一池 `badDebt > 0` 时，`claimA` 和 `claimB` 都会被阻断，即使目标池完全健康。这是有意的风险隔离；用户只能改用 `forceClaimAll`（按降级路径部分兑付）。前端必须提示该行为，不能只展示"你的 A 池奖励正常"。

**`forceClaimAll()`：跨池领取 / 坏账逃生舱**

> **UX 指引**：Normal健康态保留跨池足额领取，各非零池奖励须独立达到`minClaimAmount`；仅在`shutdownMode`或任一池`badDebt>0`时豁免最小额并允许部分兑付；**暂停满 72h 仅豁免最小额，仍为足额支付**。本入口**只核销实际支付的gross，未支付债权保留**，不会默认替用户放弃余款。仍遵守首次成功领取后的共享冷却。
>
> **健康态"全有或全无"（强制）**：`!shutdownMode && badDebtA == 0 && badDebtB == 0 && !pauseExpired` 时，任一非零池奖励低于 `minClaimAmount` 都会导致整笔 `forceClaimAll` 回滚；用户应改用 `claimA` / `claimB` 分池领取。

```solidity
function forceClaimAll() external nonReentrant {
    require(!emergencyMode || shutdownMode, "EMERGENCY_MODE");
    require(shutdownMode || !paused || block.timestamp >= pausedAt + MAX_PAUSE_DURATION, "PAUSED");
    require(lastClaimTime[msg.sender] == 0 ||
        block.timestamp >= lastClaimTime[msg.sender] + CLAIM_COOLDOWN, "COOLDOWN");

    _updateGlobalA(); _updateGlobalB(); // 状态判断包含本次完整计提新产生的坏账
    _settleUserA(msg.sender); _settleUserB(msg.sender);
    require(totalPendingA >= badDebtA && totalPendingB >= badDebtB, "DEBT_EXCEEDS_PENDING");

    uint256 rA = rewardsA[msg.sender];
    uint256 rB = rewardsB[msg.sender];
    require(rA + rB > 0, "NOTHING_TO_CLAIM");
    uint256 reserved = totalStakedB + unclaimedFeesB
        + availableRewardsA + availableRewardsB;
    uint256 balanceB = rewardTokenB.balanceOf(address(this));
    uint256 liquid = balanceB > reserved ? balanceB - reserved : 0;
    uint256 payA;
    uint256 payB;

    if (!shutdownMode && badDebtA == 0 && badDebtB == 0) {
        // 健康态（含暂停超时）须足额领取；暂停超时仅豁免 minClaim，不改为部分支付。
        if (!pauseExpired) {
            if (rA > 0) require(rA >= minClaimAmount, "BELOW_MIN_CLAIM_A");
            if (rB > 0) require(rB >= minClaimAmount, "BELOW_MIN_CLAIM_B");
        }
        require(totalPendingA >= rA && totalPendingB >= rB, "INSUFFICIENT_PENDING");
        require(liquid >= rA + rB, "INSUFFICIENT_LIQUIDITY");
        payA = rA; payB = rB;
    } else {
        // 保留原Pool A→Pool B支付优先顺序；每池只使用已出资pending上限。
        uint256 eligibleA = Math.min(rA, totalPendingA - badDebtA);
        uint256 eligibleB = Math.min(rB, totalPendingB - badDebtB);
        payA = Math.min(eligibleA, liquid);
        payB = Math.min(eligibleB, liquid - payA);
    }
    uint256 paid = payA + payB;
    require(paid > 0, "NO_PAYABLE_LIQUIDITY");
    rewardsA[msg.sender] -= payA; totalPendingA -= payA; bookedUserRewardsA -= payA;
    rewardsB[msg.sender] -= payB; totalPendingB -= payB; bookedUserRewardsB -= payB;
    lastClaimTime[msg.sender] = block.timestamp;

    _transferGross(rewardTokenB, msg.sender, paid);

    // 健康路径：完整 B 覆盖断言（余额 + 账本）。
    // 降级路径：只做账本内部一致性检查，不查真实余额，避免既有缺口阻断合法部分兑付。
    // 注意：Shutdown 一律走降级路径，即使 badDebt == 0 也不调用 _assertInvariantB。
    // 原因：Shutdown 允许部分兑付，未记录的物理缺口不得阻断合法实付；
    // 需要严格足额领取的用户应使用 claimA/claimB（它们要求 badDebt==0 并跑完整不变量）。
    if (!shutdownMode && badDebtA == 0 && badDebtB == 0) {
        _assertInvariantB();
    } else {
        require(bookedUserRewardsA <= totalPendingA && bookedUserRewardsB <= totalPendingB,
                "BOOKED_EXCEEDS_PENDING");
        require(badDebtA <= totalPendingA && badDebtB <= totalPendingB,
                "DEBT_EXCEEDS_PENDING");
    }

    emit ForceClaimedAll(msg.sender, payA, payB,
        rewardsA[msg.sender], rewardsB[msg.sender], block.timestamp);
}
```

零支付、转账税或sender扣款异常均整笔回滚，不核销债权、不刷新冷却。付款不减少badDebt，不把未付部分转预算；资金不足的余款继续留在rewards/booked/pending，补款后可再领取。事件中的remaining/unpaid字段改为“仍保留债权”，ABI/索引器不得沿用旧“已放弃”的含义。

### 5.5 EmergencyWithdrawA / EmergencyWithdrawB

**通用约定（强制）**：

- 伪代码中的 `user` 均指 `msg.sender`；紧急退出不允许代他人操作。
- **奖励保留**：紧急退出不再没收奖励（v1.2 设计决策 #3）。用户本金退出后，奖励保留在 `rewards` / `booked` / `pending` 账本，停机后可通过 `claimA/B` 领取。
- **完整计提失败**：若 `_updateGlobalX()` 超过 `MAX_CATCHUP_ITERATIONS`，用户应先调用 `crankCatchUpPool`（Emergency 下可用），再重试紧急退出。
- **冷却**：紧急退出不更新 `lastClaimTime`；共享冷却只在 claim / compound / forceClaim 成功时更新。

```solidity
require(emergencyMode == true && !shutdownMode, "NOT_EMERGENCY"); // 忽略paused
_updateGlobalA(); _settleUserA(user); // 完整到terminalRewardTime允许的冻结点
_updateGlobalB(); // A退出前先固定B历史

uint256 principal = userStakedA[user];
require(principal > 0, "NO_STAKE");
require(stakingTokenA.balanceOf(address(this)) >= totalStakedA, "PRINCIPAL_DEFICIT_A");

// 奖励保留，不没收
uint256 rewardsRetained = rewardsA[user];

userStakedA[user] = 0;
totalStakedA -= principal;
_transferGross(stakingTokenA, user, principal);

require(stakingTokenA.balanceOf(address(this)) >= totalStakedA, "PRINCIPAL_DEFICIT_A_AFTER");
emit EmergencyWithdrawn(user, Pool.A, principal, rewardsRetained, block.timestamp);
```

`emergencyWithdrawB` 与 A 对称：退出本人全部 B 本金、免锁免协议费，奖励保留；退本前要求 `balanceB >= totalStakedB`，保护全池本金；全退后清零 B 锁/WADP。另一池本金与奖励保持不变。

---

## 6. 奖励通知与治理预算调拨

### 6.1 手续费与罚金流向表

| 场景 | Token 类型 | 费率 | 罚金/费用去向 |
| --- | --- | --- | --- |
| WithdrawA（正常） | TokenA | **0**（无锁、无本金费） | 本金全额转回用户；**无** `penaltyFeeBP` / `withdrawFeeBP` 分支 |
| WithdrawB (Early Exit 本金罚金) | TokenB | `penaltyFeeBP` | **`availableRewardsB`** (留在合约)；**奖励保留**，由 `claimB` 单独兑付 |
| EmergencyWithdrawA/B | TokenB | **0** | 本金全额转回；**奖励保留**，不核销、不回流预算；停机后按正常路径领取（v1.2 决策 #3） |
| Mature Withdraw（仅 B） | TokenB | `withdrawFeeBP` / `midTermFeeBP` / 0（按持仓阶梯） | **`unclaimedFeesB`** (留存在合约，待提取) |

> **费用豁免**：Shutdown 与暂停满 72h（>=，见 §7.2 规范表）下，WithdrawB 的 Early Exit 罚金与到期手续费均为 0，不产生上述预算/手续费流向。

> **业务说明：与「Pool A 无锁无费」一致的路由**
> 正常 **`withdrawA`** 与 **`emergencyWithdrawA`** 均**不没收、不外转** Pool A 奖励；用户通过 **`claimA`** 领取（紧急状态下须待进入停机后领取）。

### 6.2 奖励注入 notifyRewardAmountX

**注资与排期分离（Operator / Timelock）**

`fundRewardsA/B(amount)`由Operator执行，仅增加对应池预算，不开启、取消或重排周期。**本项目不保留旧 `notifyRewardAmountX(amount, duration)` 兼容入口**，所有 Operator 注资统一走 `fundRewardsA/B`，不再区分 `duration`。`setRewardDurationX`仅供治理`scheduleRewardsX(0)`读取，不再赋予任何旧 `notify` 入口以排期权限。

纯注资的payer为Core识别的实际Operator调用者，不允许任填已授权的其他账户。

**前置条件**

```solidity
require(!paused && !emergencyMode && !shutdownMode, "WRONG_STATE"); // 保留原普通注资状态限制
require(amount > 0, "ZERO_AMOUNT");
```

**执行步骤（防御 FOT 变种 CEI）**

> **架构声明**：为支持允许的FOT TokenB，完成旧奖励结算后采用`Check → Interaction → Effects`，全程共享`nonReentrant`并遵守§4.6。部署前的ERC1820链下核验/部署白名单不能单独证明无ERC777用户hook；仍须审核实际Token行为和所有可达重入入口。

```solidity
// 1. 先完整结算旧周期，固化已产生的债务
_updateGlobalX();

// 2. Interaction：验证真实付款人、实收及sender实际扣款
uint256 balBefore = rewardTokenB.balanceOf(address(this));
uint256 payerBefore = rewardTokenB.balanceOf(payer);
rewardTokenB.safeTransferFrom(payer, address(this), amount);
uint256 actualAmount = rewardTokenB.balanceOf(address(this)) - balBefore;
require(payerBefore - rewardTokenB.balanceOf(payer) == amount, "SENDER_DEBIT_MISMATCH");
require(actualAmount > 0 && actualAmount <= amount, "INVALID_RECEIVED");
require(actualAmount >= Math.mulDiv(amount, BASIS_POINTS - maxTransferFeeBP,
    BASIS_POINTS, Math.Rounding.Ceil), "EXCESSIVE_FEE");

// 3. Effects：仅追加预算；payer为Core识别的真实授权付款人
availableRewardsX += actualAmount;
// rewardRate / periodFinish不变；lastUpdateTime仅按步骤1推进。
_assertInvariantB();
emit RewardsFunded(Pool.X, payer, amount, actualAmount,currentTime);
```

**治理开启、重排与取消周期（≥48h Timelock）**

`scheduleRewardsA/B(duration)`仅由治理执行，Normal/Paused可用，Emergency/Shutdown禁止。先完整结算两池旧周期；要求两池badDebt清零、B物理覆盖正常。若`duration==0`使用已配置默认`rewardDurationX`，默认0则回滚；有效时长须在`[MIN_REWARD_DURATION,MAX_REWARD_DURATION]`。

> **调用前置条件（强制）**：`periodFinishX <= T`，即旧窗口必须已经结束。若 `periodFinishX > T`（仍有活跃窗口），必须改用 `reanchorRewardsA/B()`，**不得用 `scheduleRewards` 覆盖活跃周期**。否则治理可绕过 §4.5 对活跃窗 `remainingTime` 重算与速率 clamp 的约束，等价于开后门重排。

```solidity
uint256 T = _effectiveTime();
require(periodFinishX <= T, "WINDOW_ACTIVE"); // 活跃窗口必须走 reanchorRewardsX
uint256 newRate = availableRewardsX / effectiveDuration;
require(newRate > 0 && newRate <= MAX_REWARD_RATE_X, "INVALID_RATE");
require(newRate * effectiveDuration <= availableRewardsX, "UNDERFUNDED_SCHEDULE");
uint256 headroom = (type(uint256).max - accRewardPerTokenX) / REWARD_PRECISION;
require(newRate <= headroom / effectiveDuration, "REWARD_INDEX_CAPACITY");
rewardRateX = newRate;
periodFinishX = T + effectiveDuration;
lastUpdateTimeX = T;
emit RewardScheduled(Pool.X, effectiveDuration, newRate, T, periodFinishX);
```

> **`MAX_REWARD_RATE_X` 上界**：须使用部署时一次性写入的 **`maxTotalSupplyBForRewardRateCap`**（见§3.1）按附录公式推导，禁止使用运行时`rewardTokenB.totalSupply()`。旧周期leftover及carryStranded已包含在available，不再重复相加，也不重复增加available；已确权pending不能重新排期。

`reanchorRewardsA/B()`同属≥48h治理，仅Normal/Paused可用，先完整结算两池并确认两池badDebt清零及B物理覆盖正常，再按§4.5保留的活跃窗口或过期窗口算法处理现有预算；活跃窗按原remainingTime重算，rawRate为0时使用原1 wei/秒微排放，过期窗按ceil选时长后重新floor速率。该入口**忽略**`rewardDurationX`、不接收时长参数；**目标池`availableRewards == 0`时回滚`NoRewardBudget`**；**活跃窗口重锚不得改变剩余时长**（只能保持原`remainingTime`或在预算不足时缩短），需要改变时长须先`cancelRewardScheduleX`再`scheduleRewardsX`。该入口中的微排放可短于1天，是显式schedule周期下限的既有例外，且会**提前结束**活跃窗口（`periodFinish` 从 `T+remainingTime` 变为 `T+budget`），前端与公告须披露；不改变治理等待期限。成功时发出 `RewardReanchored`（见§8.1），不得复用 `RewardScheduled`；速率被cap截断时另发 `RewardRateCapped`（见§4.5）。`cancelRewardScheduleA/B()`仅Normal/Paused可用，先完整结算，再将rate设0、finish与lastUpdate设T，未确权预算保留available。**不要求 badDebt 清零**——cancel 不移动任何资金、不新增任何排放承诺，坏债时反而更需要立即停止排放以防止继续 accrue（与 §10.3 显式列举的 recover/rebalance 阻断策略一致）。**当 `availableRewards == 0` 但周期仍活跃（`periodFinish > _effectiveTime()`）时允许执行**，event `RewardScheduleCancelled` 的 `remainingBudget = 0`；仅当 `periodFinish ≤ _effectiveTime()` 时（无活跃排放承诺可取消）回滚 `NoActiveWindow`。三种排期入口均不得由用户路径、Operator、注资或回流预算间接调用。

> **同 batch `cancel + schedule` 的边界（明确）**：`cancelRewardScheduleX` 在活跃窗口也允许执行，取消后 `periodFinishX == T`；因此在同一 `Timelock.executeBatch` 内先 cancel 再 `scheduleRewardsX` 在技术上会绕过 §4.5 对活跃窗口 `remainingTime` 与速率 clamp 的约束，等价于任意重排。本规范将其定义为**治理显式重排授权**：允许，但必须满足——① 在上线文档与治理 runbook 中单列该路径；② 监控对同一交易内同池的 `RewardScheduleCancelled` 紧接 `RewardScheduled` 组合发出告警；③ 若治理选择严格模式，门面须在同一交易内对同一池拒绝 cancel 后立即 schedule（例如使用 transient storage 标记），迫使走 `reanchorRewardsX`。不得在不声明的情况下同时声称"活跃窗不得覆盖"又允许同 batch 绕过。

重锚各分支均执行§4.5的最终候选headroom检查；取消窗口不建立新排放，不因无新窗口表示空间而失败。

### 6.3 治理 Setter 接口 (Admin Only)

必须实现以下函数以消耗事件定义。合约层为 **`onlyRole(ADMIN_ROLE)`**（及 `nonReentrant` 等）；**生产环境**下须由 **`TimelockController` 在达到 `minDelay`（例如 ≥48h）后** 调用治理门面再触发 Core（见 **§2.1.1**）。伪代码中的 `timelocked(48 hours)` **仅表示产品级延迟要求**，**不**表示在 Core 上实现同名修饰符。

已有`setFees`、`setLockDuration`、`setFeeRecipient`、`setMinEarlyExitAmountB`、`setMaxTransferFeeBP`沿用§3的参数边界和48h门面路径；模块及角色变更另走72h超级路径。固定排放供应cap不提供正常setter。

* `rebalanceBudgets(Pool from, Pool to, uint256 amt)`: 仅限 Normal / Paused；Emergency 与 Shutdown（含 Paused）下回滚 WrongState。理由：这两种状态下不能开启或重排周期，调入的预算无法发放；finalize 会把两池 availableRewards 合并计入残值，调拨不改变结果；异常状态下只保留退出与修复类入口，收缩治理面。两池先完整结算到同一个 `effectiveTime`，再检查 `badDebtA == 0 && badDebtB == 0`。不得搬走源池维持既有排期所需的预算；调拨后的两池均须满足 §4.5 排期预算约束。只减源available、加目标available，不调用任何隐式重锚；目标后续排期另走≥48h治理入口。暂停内治理调拨使用`pausedAt`；允许先在同一治理batch取消源排期再搬走其未来预算，触发`BudgetRebalanced`。
* `claimFees()`: Admin提取`unclaimedFeesB`；先完整结算两池并要求无badDebt、物理覆盖正常，清零费用后经§4.6统一出账，保留全部本金、pending和available。
* `setMaxTVLCapX(uint256 cap)`: 触发 `MaxTVLCapUpdated`。
* `setMinStakeAmountX(uint256 amt)`: 触发 `MinStakeAmountUpdated`。
* `setRewardDurationA(uint256 duration)` / `setRewardDurationB(uint256 duration)`：`duration == 0` 清除默认；否则须在 `[MIN_REWARD_DURATION, MAX_REWARD_DURATION]`；仅供治理`scheduleRewards*(0)`使用；触发 `RewardDurationUpdated`。
* `setMinClaimAmount(uint256 newAmount)`  
  - Admin Only；**≥48h** 由 Timelock 调度落实  
  - `require(newAmount <= MAX_MIN_CLAIM_AMOUNT)`  
  - 用于调整 Claim 的最小金额限制，防止 dust 攻击或 gas griefing  
  - 触发 `MinClaimAmountUpdated(oldValue, newValue, timestamp)`
```solidity
function setMinClaimAmount(uint256 newAmount)
    external
    onlyAdmin
    nonReentrant
{
    // 产品级 ≥48h 延迟由 TimelockController + 治理门面执行路径保证，非本函数内嵌修饰符。
    require(newAmount <= MAX_MIN_CLAIM_AMOUNT, "EXCEEDS_MAX");
    
    uint256 old = minClaimAmount;
    minClaimAmount = newAmount;

    emit MinClaimAmountUpdated(old, newAmount, block.timestamp);
}
```
---

## 7. 暂停与紧急操作

### 7.1 状态机与行为矩阵

| 操作 | Normal | Paused | Emergency | Emergency+Paused | Shutdown（含Paused） |
| --- | --- | --- | --- | --- | --- |
| stake / compound | ✅ | ❌ | ❌ | ❌ | ❌ |
| fund / 兼容仅注资notify | ✅ | ❌ | ❌ | ❌ | ❌ |
| 治理开启 / 取消 / 重排周期 | ⚠≥48h | ⚠≥48h，冻结时钟 | ❌ | ❌ | ❌ |
| rebalanceBudgets（仅搬预算，不改排期） | ⚠≥48h | ⚠≥48h，冻结时钟 | ❌ | ❌ | ❌ |
| recoverToken（仅账本外盈余，无状态守卫） | ⚠≥48h | ⚠≥48h | ⚠≥48h | ⚠≥48h | ⚠≥48h |
| claimFees | ⚠≥48h | ⚠≥48h，冻结时钟 | ❌ | ❌ | ❌ |
| resolveBadDebt（仅补款，不改排期） | ⚠≥48h | ⚠≥48h | ⚠≥48h | ⚠≥48h | ⚠≥48h |
| 参数 setters（§6.2 列举的 Admin setter） | ⚠≥48h | ⚠≥48h | ⚠≥48h | ⚠≥48h | ⚠≥48h |
| 超级治理（`setUserModule` / `setAdminModule` / `setAdmin` / `setOperator` / `transferSuperAdmin`） | ⚠≥72h | ⚠≥72h | ⚠≥72h | ⚠≥72h | ⚠≥72h |
| forceShutdownFinalize | ❌ | ❌ | ❌ | ❌ | ⚠≥48h，且满足 365 天宽限 / 1095 天旁路条件 |
| withdraw / claim | ✅ | ❌；满 72h（`>=`）起允许，提现免罚金/手续费，领奖豁免 minClaim，冷却与坏账检查仍生效（见 §7.2 规范表）；compound 仍禁止 | ❌ | ❌ | ✅，忽略paused，Pool B 免罚金/免手续费/免没收 |
| forceClaimAll | ✅，健康足额 / 坏账部分 | ❌；满 72h（`>=`）起允许，豁免 minClaim，冷却仍生效（见 §7.2 规范表） | ❌ | ❌ | ✅，可部分 |
| emergencyWithdraw | ❌ | ❌ | ✅，奖励保留 | ✅，奖励保留 | ❌ |
| crankCatchUpPool | ✅ | ✅，至冻结点 | ✅，至终态冻结点 | ✅，至终态冻结点 | ✅，至终态冻结点 |
| pause | ✅ | ❌ | ❌（Emergency 已隐含暂停） | ❌ | ❌ |
| unpause | ❌ | ⚠≥48h且冷却完成 | ❌ | ❌ | ❌ |
| enableEmergencyMode | ✅ | ✅ | ❌ | ❌ | ❌ |
| shutdown | ❌ | ❌ | ⚠≥48h | ⚠≥48h | ❌ |
| timeoutShutdown | ❌ | ❌ | ✅（满7天后） | ✅（满7天后） | ❌ |

**暂停 72h 退出规则（规范，其他章节以本表为准）**

令 `T = pausedAt + MAX_PAUSE_DURATION`（72h）。判断式为 `block.timestamp >= T`，即**恰好满 72h 的那一秒起即放开**；本文"超时 / 满 72h"均指此含义。本表只适用于 Paused 且非 Emergency、非 Shutdown 的状态。

| 入口 | 暂停后、`now < T` | 恰好 `now == T` | `now > T` |
| --- | --- | --- | --- |
| `withdrawA` | ❌ `PausedStatus` | ✅ | ✅ |
| `withdrawB` | ❌ `PausedStatus` | ✅，提前/到期均免罚金与手续费，不校验 `minEarlyExitAmountB` | ✅，同左 |
| `claimA` / `claimB` | ❌ `PausedStatus` | ✅，豁免 `minClaimAmount` | ✅，同左 |
| `forceClaimAll` | ❌ `PausedStatus` | ✅，豁免 `minClaimAmount`；无坏账时足额支付 | ✅，同左 |
| `stake` / `compoundB` / `fundRewards` | ❌ | ❌ | ❌ |

奖励始终只计提到 `pausedAt`，超时放开不会多发。

**与暂停计时无关、超时后仍然生效的独立条件**：
- **领取冷却**：`claimA` / `claimB` / `forceClaimAll` 共享 `CLAIM_COOLDOWN`，超时不豁免。
- **坏账**：任一池 `badDebt > 0` 时 `claimA` / `claimB` 回滚 `BadDebtExists`；`forceClaimAll` 按 §5.4 降级部分兑付。
- **资金保护**：本金覆盖检查与 `_assertInvariantB` 终检照常执行。
- **余额与额度**：`amount` 不超过本人质押、奖励非零等基本校验照常执行。

**超时只豁免**：暂停守卫本身、`minClaimAmount`、Pool B 罚金与手续费（以及随之跳过的 `minEarlyExitAmountB`）。

> **治理入口的补充语义**：
> - `resolveBadDebt` 只补款、不建立排期、不移动预算，因此不设状态守卫；Emergency / Shutdown 下仍需可用来修复坏账，但补款剩余进入 `availableRewardsB` 后在该状态下仅作为账面预算，不自动开启或重排周期。
> - 参数 setters 不改变 `terminalRewardTime` 或任何奖励时钟，但终态下修改 `feeRecipient` 会改变 `claimFees` / `forceShutdownFinalize` 的收款去向，必须纳入监控。
> - 超级治理入口（模块替换 / 角色变更 / `transferSuperAdmin`）在所有状态均按 ≥72h 路径可达；停机状态下替换模块必须重新核验 ABI 与存储布局兼容性，不得借超级路径恢复终态排放。

> **状态覆写规则**：
> 非Shutdown的Emergency状态下，`emergencyWithdrawA/B` 忽略 `paused`；进入Shutdown后改用普通清算退出入口，普通 `withdraw/claim/forceClaimAll` 忽略 `paused`。两种退出守卫不得同时生效。偿债及必要的治理维护按各自权限和安全条件执行，不能借此恢复终态排放。
>
> **暂停超时豁免（设计决策 #2）**：暂停超过 `MAX_PAUSE_DURATION`（72h）后，`withdrawA/B` 守卫放行，且 Pool B 提前退出免罚金/手续费（与 Shutdown 同等宽松）。Operator 可借此路径免除罚金，属于已披露的已知取舍。
>
> **Shutdown 费用豁免（单调性原则）**：Shutdown 作为最末状态，对用户必须不严于 Emergency。Emergency 已免本金罚金，Shutdown 必须同样豁免。具体规则：
> - Pool B 提前退出：罚金 `penaltyFeeBP` → 0
> - Pool B 到期退出：手续费 `withdrawFeeBP` / `midTermFeeBP` → 0
> - 已确权奖励：不没收，通过 `claimB` 正常领取
>
> 此即"停机后视为全部解锁：不收罚金、不收手续费、不没收奖励"。未来新增状态须按此原则校验。

**Withdraw 状态逻辑说明**

普通Withdraw与Claim操作的状态校验为：

```solidity
require(!emergencyMode || shutdownMode, "EMERGENCY_MODE");
// 暂停满 MAX_PAUSE_DURATION（72h，>=）起
if (!shutdownMode && paused()) {
    require(block.timestamp >= pausedAt + MAX_PAUSE_DURATION, "PAUSED");
}
```

其语义等价于：

- Normal 状态：允许 Withdraw。
- Paused 状态：禁止 Withdraw；**但满 72h（>=）起允许，且 Pool B 提前/到期退出均免罚金/手续费**（设计决策 #2）。
- Emergency 状态：禁止普通 Withdraw，使用 emergencyWithdraw（奖励保留）。
- Shutdown 状态：允许 Withdraw，完全忽略暂停标志；Pool B 提前退出与到期退出**均不收罚金、不收手续费、不没收奖励**（单调性原则，视为全部解锁）；锁仓与费率年龄仍按真实时间判断分支，不重启排放。

锁仓、WADP、领取冷却、Timelock、停机宽限和旁路期限均使用真实 `block.timestamp`。奖励计息单独使用§4.1的有效时钟，不能混用。

### 7.2 Pause / Unpause

暂停冻结的是奖励时钟，恢复补偿冻结时仍存在的排期。各池的恢复规则独立判断，不能无条件把全部锚点改为真实now。`pause()` 是0h防御开关，只写本地状态，不依赖全局计提、Token余额查询或可能失败的不变量检查；暂停前尚未结算的收益仍按旧份额计提，不能因此被跳过。

**暂停最长持续与超时退出（设计决策 #2）**：暂停超过 `MAX_PAUSE_DURATION`（72h）后，本金退出守卫自动放开，Pool B 提前/到期退出均免罚金/手续费。Operator 可借此免除罚金，属于已知取舍。该设计防止协议状态无限期冻结用户本金。

**暂停超时后放开领奖**：超时后 `claimA` / `claimB` / `forceClaimAll` 同样放开，奖励按 `pausedAt` 结算（不会多发）；三者同时豁免 `minClaimAmount`，避免小额奖励被永久锁住。`compoundB`、`stake`、`fundRewards` 仍关闭。

**再暂停冷却（设计决策 #2）**：解除暂停后 `REPAUSE_COOLDOWN`（48h）内不得再次暂停，防止 Operator 频繁切换状态。冷却期内 `pause()` 回滚 `RepauseCooldownActive(availableAt)`。

```solidity
// pause()：权限、终态守卫、再暂停冷却通过后，立即记录冻结点。
require(!emergencyMode && !shutdownMode, "WRONG_STATE");
require(!paused, "ALREADY_PAUSED");
if (lastUnpauseTime != 0 && block.timestamp < lastUnpauseTime + REPAUSE_COOLDOWN) {
    revert RepauseCooldownActive(lastUnpauseTime + REPAUSE_COOLDOWN);
}
paused = true;
pausedAt = block.timestamp;
unpauseAt = block.timestamp + UNPAUSE_COOLDOWN;

// 暂停期间：公开crank仍可推进至min(pausedAt, periodFinishX)。
// 所有允许的预算操作先按T=pausedAt完整结算；
// 只有≥48h治理排期能按同一T建窗，不得使用真实now重锚。

// unpause()：仅非Emergency/Shutdown且已暂停；≥48h治理且冷却完成。
require(paused && !emergencyMode && !shutdownMode, "WRONG_STATE");
require(block.timestamp >= unpauseAt, "UNPAUSE_COOLDOWN");
uint256 frozenAt = pausedAt;
uint256 delta = block.timestamp - frozenAt;
_updateGlobalA(); _updateGlobalB(); // 完整推进到min(frozenAt, periodFinishX)
_restorePoolClock(poolA, frozenAt, delta);
_restorePoolClock(poolB, frozenAt, delta);
paused = false;
pausedAt = 0;
unpauseAt = 0;
lastUnpauseTime = block.timestamp; // 记录解除暂停时间，用于再暂停冷却

function _restorePoolClock(PoolInfo storage pool, uint256 frozenAt, uint256 delta) internal {
    if (pool.periodFinish > frozenAt) {
        // 包括暂停期间由治理按冻结点新建的排期，以及 reanchorRewardsX 创建或重设的窗口（含微排放重锚）；只平移有效窗口一次。
        require(pool.lastUpdateTime == frozenAt, "CATCH_UP_INCOMPLETE");
        pool.periodFinish += delta;
        pool.lastUpdateTime += delta;
    } else {
        // 已结束/从未建立的窗口不延长、不重启，保持完成后的锚点。
        require(pool.lastUpdateTime <= pool.periodFinish, "INVALID_TIME_ANCHOR");
    }
}
```

恢复后，尚活跃排期的 `periodFinish - lastUpdateTime` 与恢复前一致，速率不因补时改变；原本已经结束的排期保持结束。后续若有预算需要再排期，必须由治理单独走 §4.5。禁止暂停与重锚各自计算一份不同的补偿区间。进入Emergency或Shutdown后禁止unpause；终态冻结点永久保留。

### 7.3 EmergencyMode（单向不可逆）

* **激活**：Operator权限，0h延迟立即生效（`enableEmergencyMode`）。**不可撤销**；激活前先从本地状态取 `cutoff = paused ? pausedAt : block.timestamp`，再写 `emergencyMode = true`、`terminalRewardTime = cutoff`、`emergencyAt = block.timestamp`。若当前已暂停，保持原 `pausedAt` 不变；若当前未暂停，同步将 `pausedAt` 设为 `block.timestamp` 以保证状态可观测一致性（Emergency 路径的 `effectiveTime` 仍走 `terminalRewardTime`，此处仅为监控与可读性）。不依赖全局计提、Token余额查询或覆盖断言，已有账目/物理缺口不能阻止这个防御开关。
* **奖励停止**：自激活起永久停止冻结点之后的新增排放、普通注资和排期；激活不改变用户份额。此前未结算区间仍须完整计提到 `min(terminalRewardTime, periodFinishX)`，再结算用户、减本金。不能先减份额再把旧收益分给剩余用户。公开crank在所有状态下可推进到各自有效上限。
* **退出**：`emergencyWithdrawA/B` 使用 `require(emergencyMode && !shutdownMode)`，完全无视暂停；免锁、免协议费，**奖励保留在账本**（v1.2 设计决策 #3）。A紧急退出前须先完成两池旧区间计提；B紧急退出结算B。奖励账目缺口不应通过普通B不变量阻断已经满足本金保护的紧急返本，但不豁免本金足额覆盖、FOT检查及用户账本正确性。**注意**：Emergency 已免本金罚金；按单调性原则，后续的 Shutdown 必须同样宽松或更宽松（见 §7.4）。
* **超时停机（设计决策 #3）**：紧急模式满 `EMERGENCY_MAX_DURATION`（7天）后，任何人可调用 `timeoutShutdown()` 推进到停机状态。该入口不依赖治理活性，解决"治理不执行时奖励可能无限期冻结"的问题。未满 7 天时回滚 `EmergencyTimeoutNotReached(availableAt)`。`timeoutShutdown` 复用 `ShutdownActivated` 事件，`sender` 为实际触发者（任意地址）。
* **边界**：资产行为或历史账本损坏而无法完成计提/结算时，须另行修复或迁移，不承诺任意异常状态下无条件退出。A普通/Shutdown退本的独立性按§5.3执行；Emergency A仍有上述跨池计提依赖。
* **治理**：仅开放紧急退出、crank、真实偿债、必要维护及延迟Shutdown等明确路径；治理模块仍属升级信任边界，不能宣称单向开关消除了所有治理风险。
* **既有奖励冻结与治理活性**：Emergency期间，`claimA` / `claimB` / `forceClaimAll`均不可用；已在Normal全退本金、但仍保留奖励的用户也受此限制，零本金不能调用紧急退出。未实际领取的已记账奖励继续保留在 `rewards` / `booked` 并由 `pending` 预留；尚未settle的合法债权仍由完整pending覆盖，不因冻结而核销。领取恢复可通过：① Admin经≥48h Timelock路径激活Shutdown；② 任何人调用 `timeoutShutdown()`（满7天后）。

### 7.4 ShutdownMode (彻底清扫)

* **激活**：前提是 `emergencyMode == true`，经 **Timelock调度后的Admin路径**激活（延迟 **≥48h**），或由任何人调用 `timeoutShutdown()`（满 `EMERGENCY_MAX_DURATION` 后）。只设置 `shutdownMode`、真实 `shutdownAt`，沿用 `terminalRewardTime`；不要求先解除暂停、不恢复排放，也不依赖可能失败的计提、Token查询或余额断言。
* **退出**：采用§7.1的Shutdown守卫，普通提款/领奖忽略paused。**单调性原则（强制）**：Shutdown 作为最末状态，对用户必须不严于 Emergency。Emergency 已免本金罚金（且奖励保留）；Shutdown 必须更宽松或等价——具体规则：
  - Pool B 提前退出：罚金 → 0
  - Pool B 到期退出：手续费 → 0
  - 已确权奖励：**不没收**，通过 `claimB` 正常领取；账目存在缺口时按 `forceClaimAll` 降级兑付，未付部分保留为用户债权
  - **本金优先**：`withdrawB` 的终检与 `emergencyWithdrawB` 一致，只要求退本前后 `balanceB >= totalStakedB` 且账本自洽（`_assertLedgerConsistency`），不要求完整 `required`；奖励账目缺口不阻断本金足额的退本（§1.2）
  - 即：**停机后视为全部解锁——不收罚金、不收手续费、不没收奖励、奖励缺口不扣住本金**

  退出前按对应池完整结算到 `min(terminalRewardTime, periodFinishX)`；终态不重排。
* **僵尸死锁防护**：保留原365天宽限和1095天旁路；旁路只放宽“所有本金已退出”的条件，不放宽用户本金/奖励的实际资金保护。

```solidity
// SHUTDOWN_GRACE_PERIOD = 365 days、SHUTDOWN_DEADLOCK_BYPASS = 1095 days（§3.1）
function forceShutdownFinalize() external onlyAdmin nonReentrant {
    require(shutdownMode, "NOT_SHUTDOWN");
    require(!shutdownFinalized, "ALREADY_FINALIZED"); // 已达稳态，不再有可清扫残值（见"幂等与事件语义"）
    require(block.timestamp >= shutdownAt + SHUTDOWN_GRACE_PERIOD, "GRACE_PERIOD_NOT_MET");
    if (block.timestamp < shutdownAt + SHUTDOWN_DEADLOCK_BYPASS) {
        require(totalStakedA == 0 && totalStakedB == 0, "STILL_STAKED");
    }

    // 两池完整计提到各自 min(terminalRewardTime, finish)；分片不足先 crankCatchUpPool
    _updateGlobalA(); _updateGlobalB();
    require(badDebtA == 0 && badDebtB == 0, "BAD_DEBT_EXISTS");
    require(bookedUserRewardsA <= totalPendingA && bookedUserRewardsB <= totalPendingB,
            "BOOKED_EXCEEDS_PENDING");

    bool hasRemainingStake = totalStakedA != 0 || totalStakedB != 0;
    uint256 keptA = totalStakedA != 0 ? totalPendingA : bookedUserRewardsA;
    uint256 keptB = totalStakedB != 0 ? totalPendingB : bookedUserRewardsB;
    uint256 removableOrphan = (totalPendingA - keptA) + (totalPendingB - keptB);

    // 任何剩余质押存在时，两池完整 pending 均保留，包含尚未逐用户 settle 的债权。
    uint256 protectedB = totalStakedB + keptA + keptB;
    uint256 bookResidual = availableRewardsA + availableRewardsB
                         + unclaimedFeesB + removableOrphan;
    uint256 balanceB = rewardTokenB.balanceOf(address(this));
    require(stakingTokenA.balanceOf(address(this)) >= totalStakedA, "PRINCIPAL_A_DEFICIT");
    require(balanceB >= protectedB, "USER_LIABILITIES_UNFUNDED");
    uint256 sweep = Math.min(bookResidual, balanceB - protectedB);
    uint256 protocolResidualWrittenDown = bookResidual - sweep;
    if (sweep > 0) {
        require(feeRecipient != address(0) && feeRecipient != address(this), "INVALID_FEE_RECIPIENT");
    }

    // Effects：只清理协议残值，不动本金/booked/用户奖励/指数/terminalRewardTime
    uint256 trimmedA = totalPendingA - keptA;
    uint256 trimmedB = totalPendingB - keptB;
    totalPendingA = keptA; totalPendingB = keptB;
    availableRewardsA = 0; availableRewardsB = 0;
    unclaimedFeesB = 0;
    rewardRateA = 0; rewardRateB = 0;
    periodFinishA = lastUpdateTimeA; periodFinishB = lastUpdateTimeB;

    if (sweep > 0) {
        _transferGross(rewardTokenB, feeRecipient, sweep);
    }
    require(rewardTokenB.balanceOf(address(this)) >= protectedB, "USER_LIABILITIES_UNFUNDED");
    _assertInvariantB();

    if (trimmedA > 0) emit OrphanTrimmed(Pool.A, keptA + trimmedA, keptA, trimmedA, block.timestamp);
    if (trimmedB > 0) emit OrphanTrimmed(Pool.B, keptB + trimmedB, keptB, trimmedB, block.timestamp);
    emit ShutdownResidualSwept(protectedB, bookResidual, sweep, protocolResidualWrittenDown, block.timestamp);
    // 完成事件仅在首次达到"无剩余本金、pending 已裁至 booked"稳态时发出；置位后入口处 ALREADY_FINALIZED 拒绝再次调用。
    if (!shutdownFinalized && !hasRemainingStake) {
        shutdownFinalized = true;
        emit ProtocolShutdownComplete(block.timestamp);
    }
}
```

> **语义**：实际清扫不超过账面协议残值和真实用户保护资金之外的现金。只允许预算、协议费用及已证明无人拥有的orphan承担残值减记，并发事件；不得减记用户本金、保留pending或booked。实际余额连 `protectedB` 都不足时整体回滚，保留原账本，等待真实补款，不伪报完成。某池无本金时可将该池pending裁至booked；1095天旁路后仍有本金的池完整保留pending供之后settle/claim，另一池是否有本金不影响本池判断。
>
> finalize后用户仍能提本金、领取保留奖励；该动作不是销毁合约或关闭用户退出。Emergency后不再有stake/compound，finalize至少在Shutdown满365天后执行，旧B仓位自然已超过90天最大锁期。Shutdown下已按单调性原则免罚金/免手续费/免没收，详见§7.4”退出”条目。
>
> 在两池本金全部退出之前，可再次调用finalize，但每次均须满足相同时间、计提、无badDebt及物理保护条件。第一次已清零的预算/费用不会重复计入残值；某池本金未全部退出前，该池完整pending继续保留。该池本金后续全部退出且已逐用户settle后，可再次finalize将该池pending裁至booked、按同样现金上限清扫真正orphan。两池本金均为0的那次finalize执行成功后置 `shutdownFinalized = true`，此后再调用以 `AlreadyFinalized` 回滚（理由见"幂等与事件语义"）。recover不得提前裁剪pending，也不得把未settle债权当盈余；第三方捐赠不重启排期。

> **门面接入（强制）**：`forceShutdownFinalize` 属 Admin 路径，必须经 ≥48h Timelock → `DualPoolStakingAdmin`（`onlyGovernanceTimelock`）→ Core `onlyRole(ADMIN_ROLE)`。门面与 `IDualPoolStakingAdmin` 必须提供该 wrapper（§2.1.1），不得遗漏，也不得改用通用 call。

> **资金优先级（强制）**：`protectedB = totalStakedB + keptA + keptB` 是绝对下限。任何情况下 `transferGross` 之后 `rewardTokenB.balanceOf(this) < protectedB` 必须整体回滚。`protocolResidualWrittenDown > 0` 只允许减记协议预算、协议手续费与已证明无人拥有的 orphan，**永不**减记本金、booked 或保留 pending。

> **orphan 裁剪前提（强制）**：无剩余本金时把 `totalPendingX` 裁至 `bookedUserRewardsX` 的前提是：所有减少 `totalStakedX` 的退出路径（`withdrawA/B`、`emergencyWithdrawA/B`）都先 settle 用户奖励、再减份额。`withdrawB` 的 Early Exit 分支仅 settle 不 forfeit（奖励保留）；`emergencyWithdrawA/B` 同样仅 settle 不 forfeit（奖励保留）。因此 `totalStakedX == 0 ⇒ 不存在未 settle 的合法奖励债权`，且奖励保留在 `bookedUserRewards` 不被裁剪。由回归测试 `testRegress_FinalizeKeepsBookedRewardsAfterAllEmergencyExit` 保证。任何未来新增的退出路径若违反该顺序，必须先修订本节，不得直接复用裁剪逻辑。

> **TokenA 盈余（明确）**：finalize 只检查 `stakingTokenA.balanceOf(this) >= totalStakedA`，不清扫也不减记 TokenA 盈余。误转/捐赠的 TokenA 仍留在合约，只能由 48h 治理通过 `recoverToken(tokenA)` 处理；finalize 不得把 TokenA 计入 `bookResidual`。

> **catch-up 不完整（明确）**：`_updateGlobalA/B` 在跨度超过 `MAX_CATCHUP_ITERATIONS × MAX_DELTA_TIME` 时回滚 `CatchUpIncomplete`。finalize 不负责循环推进；治理须先对两池多次调用公开 `crankCatchUpPool`，再重试 finalize。

> **`feeRecipient` 防护（强制）**：当 `sweep > 0` 时，`feeRecipient` 必须非零且不等于 Core，否则回滚 `InvalidFeeRecipient`。`sweep == 0` 时不强制（无转账发生），但部署与运行检查仍应保证其非零。

> **幂等与事件语义（强制）**：达到稳态之前，重复调用 finalize 必须幂等：已清零的预算/费用/orphan 不再重复计入、不再重复清扫。`ShutdownResidualSwept` 每次成功执行都可发出（可能 `swept = 0`）；`ProtocolShutdownComplete` 仅在首次达到"无剩余本金、pending 已裁至 booked"稳态时发出一次，由 `shutdownFinalized` 布尔状态去重。**达到稳态后，finalize 以 `AlreadyFinalized` 回滚**。理由：稳态时两池本金为 0、pending 已裁至 booked、预算与手续费已清零、奖励速率为 0，且 Shutdown 下不能再注资或排期，此后不会产生任何新的可清扫残值，再次调用的结果必然是 `swept = 0`；明确回滚比静默成功更容易让调用方判断协议已经收尾。该状态字段只决定能否再次调用和是否发出完成事件，不参与任何资金计算。由测试 `testFinalizeRevertsWhenAlreadyFinalized` 验证。

> **`protocolResidualWrittenDown` 策略（明确）**：采用容错模式——finalize 允许在既有物理缺口（`badDebt == 0` 但 `balanceB < required`）存在时执行，但缺口只能由协议残值承担；`balanceB < protectedB` 时整体回滚。写减必须通过 `ShutdownResidualSwept.protocolResidualWrittenDown` 与 P0 监控暴露，不得静默。若治理选择严格模式，可在 finalize 前额外 `require(balanceB >= required)`。

> **按池裁剪（明确）**：keptX 只看本池 totalStakedX：有本金则 keptX = totalPendingX，无本金则 keptX = bookedUserRewardsX。理由有两条。一是 totalPendingX 只由 _updateGlobalX 按 totalStakedX 计提，与另一池无关。二是「orphan 裁剪前提」已经保证 totalStakedX == 0 ⇒ 本池不存在未 settle 的合法债权。跨池保留不增加用户保护，只会在另一池有残留仓位时一直锁住已证明无人拥有的 orphan。hasRemainingStake 只决定是否发出 ProtocolShutdownComplete，不参与资金计算。由测试 testFinalizeTrimsOnlyPoolWithoutStake 保证。

> **宽限与旁路时钟（强制）**：365 天与 1095 天均按真实 `block.timestamp` 计算，不得使用 `_effectiveTime()`、`terminalRewardTime` 或 `pausedAt`；`shutdownMode == true ⇒ shutdownAt != 0` 为状态不变量。

> **`periodFinish` 语义（明确）**：finalize 把 `periodFinishX` 设为 `lastUpdateTimeX`，只是关闭窗口，不是把锚点推进到 `terminalRewardTime`；不得写成 `periodFinish = terminalRewardTime`。

> **FOT 与清扫（明确）**：清扫按 §4.6 的 gross 出账，`sweep` 是金库扣除额，`feeRecipient` 实收可能更低；若隐含税率超过 `maxTransferFeeBP`，`transferGross` 回滚，finalize 被阻塞，治理须先调整上限或更换 Token。token 销毁的税费不从 `protocolResidualWrittenDown` 中扣除，事件中的 `swept` 为 gross。

### 7.5 resolveBadDebt（坏账物理修复）

> **治理策略声明 (Cross-pool Injection)**：真实补款先偿A、再偿B；若仍有多余TokenB（`rem > 0`），并入 `availableRewardsB`。这是保留的跨池预算政策，**不自动开启或重排周期**；Emergency/Shutdown下仅保留为账面预算或最终残值。

生产资金路径固定为：**持币的48h Timelock授权Core → Timelock经门面调用 → Core从该真实payer单跳拉款**。门面只暴露 `resolveBadDebt(amount)`，内部固定payer为该门面对应的48h Timelock；Core若保留 `resolveBadDebt(address payer, uint256 amount)`，必须从持ADMIN_ROLE的调用门面取得其immutable `timelockGovernance()`绑定并校验payer一致，禁止调用者任填已给Core授权的用户。门面源码、地址及角色必须按治理配置审核。

门面必须以 `public immutable address timelockGovernance` 暴露该 getter；Core 的 `onlyAdmin`（`onlyRole(ADMIN_ROLE)`）保证 `msg.sender` 为审核过的门面。

```solidity
// Core语义；门面内部固定传入其48h Timelock，不从门面中转Token。
function resolveBadDebt(address payer, uint256 amount) external onlyAdmin nonReentrant {
    // onlyAdmin已限制msg.sender为审核过的治理门面；取其现有immutable绑定。
    address governancePayer = IDualPoolStakingAdmin(msg.sender).timelockGovernance();
    require(payer == governancePayer && payer != address(0) && payer != address(this), "INVALID_PAYER");
    require(amount > 0, "ZERO_AMOUNT");
    _updateGlobalA(); _updateGlobalB(); // 包含本次计提新增缺口
    require(badDebtA > 0 || badDebtB > 0, "NO_BAD_DEBT");

    // FOT入账例外：先Interaction后Effects，在共享重入锁内按真实实收记账。
    // 辅助函数须执行§4.6的payer/Core余额差与最大损耗检查。
    uint256 rem = _transferInMeasured(rewardTokenB, payer, amount);
    uint256 totalRepaid = 0;

    if (rem > 0 && badDebtA > 0) {
        uint256 repayA = Math.min(rem, badDebtA);
        badDebtA -= repayA; rem -= repayA;
        totalRepaid += repayA;
        emit BadDebtResolved(Pool.A, repayA, block.timestamp);
    }
    if (rem > 0 && badDebtB > 0) {
        uint256 repayB = Math.min(rem, badDebtB);
        badDebtB -= repayB; rem -= repayB;
        totalRepaid += repayB;
        emit BadDebtResolved(Pool.B, repayB, block.timestamp);
    }
    if (totalRepaid > 0) emit BadDebtResolvedTotal(totalRepaid, block.timestamp);

    // 用户债权已在pending：补款不得重复增加pending，也不自动重排。
    if (rem > 0) availableRewardsB += rem;
    _assertInvariantB();
}
```

生产测试须覆盖真实 `Timelock.executeBatch`：由持币Timelock对Core授权本次金额，再调门面resolve，必要时在同batch清零剩余授权；不能仅mock调用者来代替资金链路。补款按实收核减badDebt，不按请求额核销。

仅有外部物理损失、没有已记录badDebt时，应真实补入代币恢复覆盖；这种恢复资金不再增加available/pending。不得通过fund把同一笔修复资金又记作未来预算；实际资金不足不能靠虚增badDebt解除。

### 7.6 recoverToken（防窃取修正）

**TokenA / TokenB**（协议记账的代币）仅可回收账本之外的盈余；**其他 ERC20**（协议不记账，例如误转入的代币）可全额回收，使用 `safeTransfer` 直接转出，不经 `_transferGross` 的 FOT 校验。**前提**：协议只对 TokenA 与 TokenB 记账；未来如新增需要记账的代币，必须同步为其增加保护分支。

**状态与结算策略（强制）**：`recoverToken` **不设状态守卫**——Normal/Paused/Emergency/Shutdown 均可调用。recover 只移动账本之外的盈余，其安全边界由 excess 覆盖检查保证，而非状态机；紧急/停机状态下清理误转或外部转入代币的需求反而更高（与 §2.2「治理模块/权限修复不应被资产缺口阻断」一致）。**TokenA 路径不要求结算**：`totalStakedA` 不随 accrual 变化，A 的覆盖检查独立于 B 账本，B 的 catch-up 不得阻断 A 回收。**TokenB 路径必须先完整结算两池**（`_updateGlobalA(); _updateGlobalB();`），确保 `badDebtA/B`、`totalPendingA/B`、`availableRewardsA/B` 均为最新，再按完整 `required` 保护；分片不足时治理应先公开 `crankCatchUpPool` 再重试。

```solidity
require(amount > 0 && to != address(0) && to != address(this), "INVALID_RECOVERY");
// TokenA只恢复全池本金之外的真实盈余，不用B不变量阻断独立A资产检查；A路径不结算。
if (token == address(stakingTokenA)) {
    uint256 balanceA = stakingTokenA.balanceOf(address(this));
    require(balanceA > totalStakedA, "NO_EXCESS_TOKEN_A");
    require(amount <= balanceA - totalStakedA, "CANNOT_RECOVER_STAKED_TOKEN_A");
}
else if (token == address(rewardTokenB)) {
    // TokenB路径先完整结算两池，确保badDebt与required为最新
    _updateGlobalA(); _updateGlobalB();
    require(badDebtA == 0 && badDebtB == 0, "BAD_DEBT_EXISTS");
    // 必须保护本金、待付负债、预算与手续费（与 _assertInvariantB required 一致）
    uint256 required = totalStakedB + totalPendingA + totalPendingB
                      + availableRewardsA + availableRewardsB + unclaimedFeesB;
    uint256 balance = rewardTokenB.balanceOf(address(this));
    require(balance > required, "NO_EXCESS_TOKEN_B");
    require(amount <= balance - required, "EXCEEDS_EXCESS");
} else {
    token.safeTransfer(to, amount);
    emit TokenRecovered(address(token), to, amount);
    return;
}

_transferGross(IERC20(token), to, amount);
// 转后再次校验对应资产保护；TokenB必须仍覆盖完整required，不能用booked替代pending。
emit TokenRecovered(token, to, amount);
```

> **收款地址（设计决策 L-1）**：`to` 仅禁止 `address(0)` 与 Core，**不限定为 `feeRecipient`**。理由：① 可回收资产已限定为账本之外的盈余，用户本金与全部负债受 excess 检查保护；② 限定为 `feeRecipient` 无法防御已被攻破的治理，因为 `feeRecipient` 本身也由同一治理经 48h 设置；③ 误转资产的合理去向通常是原转账人，需支持直接退还。真正的保护是 ≥48h Timelock：社区可在执行前发现并撤资。监控应对每一笔 `TokenRecovered` 告警，并核对 `to` 与治理提案一致。

> **`forceShutdownFinalize`** 清扫同样经 `_transferGross` 转至 `feeRecipient`。recover不重排、不改份额或预算；全部pending（含未settle债权和保守保留的orphan）均计入required，且TokenB须无badDebt。

---

## 8. 事件与自定义错误系统

### 8.1 核心事件定义

```solidity
enum Pool { A, B }

// ── 用户操作事件 ──────────────────────────────────────────────────────────
event Staked(address indexed sender, Pool indexed pool, uint256 received, uint256 time);
event Withdrawn(address indexed user, Pool indexed pool,uint256 amount, uint256 feeOrPenalty, bool isEarly);
event Claimed(address indexed user, uint256 paidA, uint256 paidB, uint256 timestamp);
event ForceClaimedAll(address indexed sender, uint256 payA, uint256 payB, uint256 rewardsA, uint256 rewardsB, uint256 currentTime); 
event Compounded(address indexed user, uint256 amountA, uint256 amountB, uint256 newUserStakedB, uint256 newUnlockTimeB);
event EmergencyWithdrawn(
    address indexed user,Pool indexed pool, uint256 principal, uint256 rewardsRetained,  uint256 at
);

// ── 管理员与系统操作事件 ──────────────────────────────────────────────────
event RewardsFunded(Pool indexed pool, address indexed sender, uint256 amount, uint256 received, uint256 currentTime);
event RewardScheduled(Pool indexed pool, uint256 effectiveDuration, uint256 newRate, uint256 time, uint256 periodFinish);
event RewardReanchored(Pool indexed pool, bool wasActive, uint256 duration, uint256 newRate, uint256 time, uint256 periodFinish);
event RewardRateCapped(Pool indexed pool, uint256 requestedRate, uint256 appliedRate, uint256 carriedOver); // 重锚速率被截断时发出；carriedOver 留在 availableRewards（§4.5）
event RewardScheduleCancelled(Pool indexed pool, uint256 remainingBudget, uint256 at);
event PoolCatchUpCranked(Pool indexed pool, uint256 lastUpdateTime, bool isCatchUp, uint256 currentTime);
event BudgetRebalanced(Pool indexed from, Pool indexed to, uint256 amount, uint256 at);
// Paused 沿用 OZ Pausable 原生事件；Unpaused 改用自定义事件以记录完整恢复信息：
//   event Paused(address account);
event UnpausedAt(address indexed sender, uint256 frozenAt, uint256 delta, uint256 currentTime);
// 暂停时间点通过公开状态 pausedAt 读取。
event UserModuleUpdated(address indexed oldUserModule, address indexed newUserModule, uint256 currentTime);
event AdminModuleUpdated(address indexed oldAdminModule, address indexed newAdminModule, uint256 currentTime);
event SuperAdminTransferred(address indexed oldSuperAdmin, address indexed newSuperAdmin, uint256 currentTime);
event EmergencyModeActivated(address indexed sender, uint256 currentTime);
event ShutdownActivated(address indexed sender, uint256 shutdownAt, uint256 currentTime); 
event ProtocolShutdownComplete(uint256 at);
event ShutdownResidualSwept(uint256 protectedB, uint256 bookResidual, uint256 swept, uint256 protocolResidualWrittenDown, uint256 at);
event OrphanTrimmed(Pool indexed pool, uint256 pendingBefore, uint256 pendingAfter, uint256 trimmed, uint256 at);
event BadDebtResolved(Pool indexed pool, uint256 amount, uint256 at); 
event BadDebtResolvedTotal(uint256 totalRepaid, uint256 at);
event InsufficientBudget(Pool indexed pool, uint256 shortfall, uint256 currentTime); 
event TokenRecovered(address indexed token,address indexed to, uint256 amount);
event FeesClaimed(address indexed sender, address indexed feeRecipient, uint256 amount, uint256 currentTime);
event ResidualWrittenDown(uint256 amount, uint256 cumulative, uint256 time);
event OutboundTransfer(address token, address to, uint256 grossAmount, uint256 netReceived);
// ── 角色事件（DualPoolRoles）──
event AdminUpdated(address indexed oldAdmin, address indexed newAdmin);
// 资金覆盖异常没有对应的事件，违反时交易以 InvariantViolation 回滚，监控方式见 §10.3。

// ── 治理门面事件（DualPoolStakingAdmin）──────────────────────────────────
// Core 事件中的 msg.sender 只会是门面地址，无法区分 48h / 72h 来源；
// 门面必须额外发出 FacadeExecuted 以辅助索引器归因。
// 注意：FacadeExecuted 与 Core 调用同属一笔交易的原子操作，
// Core 调用 revert 时该事件会一并回滚；失败意图由 Timelock 事件链追踪（见 §8.1）。
event FacadeDeployed(address indexed core, address indexed timelockGovernance, address indexed timelockSuper);
event FacadeExecuted(bytes4 indexed selector, address indexed timelock, uint256 currentTime);

// ── 参数变更事件 ──────────────────────────────────────────────────────────
event FeeRecipientUpdated(address indexed oldAddr, address indexed newAddr, uint256 currentTime);
event FeesUpdated(uint256 penaltyBP, uint256 withdrawBP, uint256 midTermBP, uint256 currentTime);
event LockDurationUpdated(uint256 oldLockDuration, uint256 newLockDuration, uint256 currentTime);
event MinClaimAmountUpdated(uint256 oldMinClaimAmount, uint256 newMinClaimAmount, uint256 currentTime); 
event MaxTVLCapUpdated(Pool indexed pool, uint256 oldCap, uint256 newCap, uint256 currentTime);
event MinStakeAmountUpdated(Pool indexed pool, uint256 oldAmount, uint256 newAmount, uint256 currentTime);
event RewardDurationUpdated(Pool indexed pool, uint256 oldRewardDuration, uint256 newRewardDuration, uint256 currentTime);
event MinEarlyExitAmountBUpdated(uint256 oldEarlyExitAmount, uint256 newEarlyExitAmount, uint256 currentTime);
event MaxTransferFeeBPUpdated(uint256 oldMaxTransferFeeBP, uint256 newMaxTransferFeeBP, uint256 currentTime);
```

**事件语义修订**：`ForceClaimedAll.rewardsA/rewardsB` 表示支付后仍保留在用户rewards中的债权，**不表示已放弃**；实际支付才减少pending/booked，不因部分付款减少badDebt。零支付回滚，不发成功事件；健康Normal跨池足额领取仍逐池检查minClaim，只有坏账/Shutdown/暂停超时路径豁免该门槛。索引器、前端与ABI须随实现更新，不能沿用旧版”未付即没收”的解释。

**事件时间字段约定（强制）**：所有事件的 `at` / `currentTime` 字段一律使用**真实 `block.timestamp`**。会计与奖励计算使用 `_effectiveTime()`；在 Paused / Emergency / Shutdown 下两者可能不同。监控与索引器不得把事件时间用于奖励计算，只能用于展示与审计。

`EmergencyModeActivated` / `ShutdownActivated` 记录真实触发时间；前端/监控同时读取公开 `terminalRewardTime` 作为永久计息截止点。emit后再revert的事件不会留在链上，监控必须主动读状态与失败交易。

`OutboundTransfer(address token,address to,uint256 grossAmount,uint256 netReceived)`由 `_transferGross` 发出（定义于 `DualPoolRewardEngine`）并纳入调用日志索引；`UserModuleUpdated`、`AdminModuleUpdated`、`SuperAdminTransferred` 及 AccessControl 角色事件沿用/新增既有风格 ABI。**FeesClaimed(address indexed sender, address indexed feeRecipient, uint256 amount, uint256 currentTime) 已冻结，由 AdminModule 在手续费结转时发出。 `(address indexed recipient, uint256 amount, uint256 at)` 三项信息。** 最小提前退出额、最大转账损耗等setter也须记录新旧值，对应 MaxTransferFeeBPUpdated, 不能只改状态而无可索引记录。

**`EmergencyWithdrawn` 字段说明**：`principal` 为退回的本金（A 池为 TokenA wei，B 池为 TokenB wei）；`rewardsRetained` 为退出时保留在账上的奖励，停机后可领取。

**治理门面事件**：`FacadeDeployed` 在门面构造时一次性触发，记录 `core` / `timelockGovernance` / `timelockSuper` 三元组，供索引器建立门面身份与两个 Timelock 的绑定。`FacadeExecuted` 在门面每个 wrapper 入口触发（必须在调用 Core **之前**），记录 `selector` 与 `timelock`（即 `msg.sender`），使链下可区分 48h / 72h 来源——Core 事件中的 `msg.sender` 只是门面地址，本身无法区分锁。

**`FacadeExecuted` 原子性语义（强制）**：`FacadeExecuted` 与后续 Core 调用同属一笔交易的原子操作。**当 Core 调用 revert 时，`FacadeExecuted` 会一并回滚**，这与 EVM 原子性一致，并非实现缺陷。facade **严禁**使用 try/catch 吞掉 Core 的 revert，否则 Timelock 会把失败的提案错误地标记为 `Done`，造成治理状态机错位（治理系统认为提案已执行、但 Core 状态实际未变更）。

**失败意图的追踪路径（强制）**：链下对"已提案但执行失败"的识别应依赖 TimelockController 自身的事件链，而非 facade 的 `FacadeExecuted`：

* 监听两把 Timelock 的 `CallScheduled(target == facadeAddress, data)`，以 emitting 的 Timelock 地址区分 48h / 72h；
* 匹配同一把 Timelock 的 `CallExecuted(id)` / `CallCancelled(id)` 以确定最终结果；
* 若 `CallScheduled` 之后既无 `Executed` 也无 `Cancelled` 且已过 `minDelay`，则视为执行时 revert。

该方案与 Aave / Compound / OZ Governor 生态的标准监控模型一致，其信息量严格多于 facade 自有的 `FacadeExecuted`（额外覆盖失败与取消路径）。监控与索引器不得把"无 `FacadeExecuted` 事件"解读为"facade 未被调用"——它也可能是 facade 被调用但 Core revert 导致事件回滚。

### 8.2 自定义错误定义

```solidity
// ── 通用 / 状态 ────────────────────────────────────────────
error ZeroAmount();
error ZeroAddress();
error WrongState();
error ContractPaused();
error PausedStatus();
error EmergencyStatus();
error AlreadyEmergencyMode();
error AlreadyShutDown();
error CatchUpIncomplete();
error UnpauseCooldownActive(uint256 unpauseAt);
error RepauseCooldownActive(uint256 availableAt);
error EmergencyTimeoutNotReached(uint256 availableAt);
error InvariantViolation(uint256 actual, uint256 required);
error AlreadyFinalized();

// ── 权限与模块 ────────────────────────────────────────────
error SelfTransferForbidden();
error RoleUpdateForbidden(bytes32 role, address account);
error RenounceForbidden(bytes32 role, address callerConfirm);
error RenounceOwnershipForbidden();
error ModuleNotSet();
error ModuleNotContract();
error NotCurrentAdmin(address account);  
error DirectCallForbidden(); 

// ── 治理门面（DualPoolStakingAdmin）──────────────────────
error NotGovernanceTimelock();  // 非 48h Timelock 调用治理函数
error NotSuperTimelock();       // 非 72h Timelock 调用超级权限函数
error SameAddress();            // 构造时两把 Timelock 地址相同

// ── 部署构造 ──────────────────────────────────────────────
error SameToken();
error NotAContract();
error InvalidTokenDecimals();
error CapZero();
error RateTooSmall();
error UnpauseCooldownTooShort();
error UnpauseCooldownTooLong();

// ── 参数 setter ───────────────────────────────────────────
error InvalidLockDuration();
error InvalidFeeRecipient();
error InvalidMaxTransferFeeBP();
error InvalidMinClaimAmount();
error InvalidRewardDuration();
error InvalidPenaltyFee();
error InvalidWithdrawFee();
error InvalidMidTermFee();

// ── 质押 / 提现 / 奖励账本 ────────────────────────────────
error BelowMinStake();
error CapExceeded();
error InsufficientCoverage();
error RewardShareLimit();
error InvalidStakeTimestamp();
error InvalidAmount();
error PrincipalDeficit(Pool pool, uint256 balance, uint256 required);
error PayerDeductionMismatch();
error ReceivedExceedsAmount();
error FeeExceedsCap();
error VaultDebitMismatch(uint256 expected, uint256 actual);
error InvalidNetReceived(uint256 gross, uint256 net);
error BadDebtExists();
error BookedRewardsExceedPending();
error DebtExceedsPending();

// ── claim / compound / emergency ──────────────────────────
error ClaimCooldownActive(uint256 availableAt);
error NothingToClaim();
error NothingToCompound();
error BelowMinClaim();
error InsufficientPending();
error InsufficientBooked();
error InsufficientLiquidity();
error NoPayableLiquidity();
error BelowMinEarlyExitB();
error NoStake();

// ── 排期治理 / 预算调拨 ───────────────────────────────────
error WindowActive();
error NoActiveWindow();
error NoRewardBudget();
error InvalidRate();
error UnderfundedSchedule();
error RewardIndexCapacity();
error SamePool();
error ScheduleUnderfunded();
error InsufficientFreeBudget();

// ── Shutdown / 停机清扫 ───────────────────────────────────
// 伪代码中的 "BOOKED_EXCEEDS_PENDING" 统一映射为既有 error BookedRewardsExceedPending()
error NotShutdown();
error GracePeriodNotMet();
error StillStaked();
error AlreadyFinalized();        // 已达稳态（shutdownFinalized == true）后再次调用 finalize
error UserLiabilitiesUnfunded();
error PrincipalADeficit();

// ── 代币回收 ──────────────────────────────────────────────
error InvalidRecovery();
error NoExcessTokenA();
error CannotRecoverStakedTokenA();
error NoExcessTokenB();
error ExceedsExcess();

// ── 坏账偿还 resolveBadDebt（§7.5）───────────────
error InvalidPayer();
error NoBadDebt(); 
```

> **实现一致性说明**：本节错误名与当前实现（src/core/*.sol、src/governance/*.sol）保持一致。正文伪代码中出现的字符串错误消息（如 `"BAD_DEBT_EXISTS"`、`"PAUSED"`）仅用于说明语义，规范错误名以本节为准。

> **部署角色交接（Core + 模块 + 门面）**：标准顺序为
> 1. 部署 48h / 72h 两个 `TimelockController`，配置 proposer / executor / canceller，`minDelay` 分别为 ≥48h / ≥72h。
> 2. 部署 `DualPoolUserModule` 与 `DualPoolAdminModule`。
> 3. 部署 `DualPoolStaking`（deployer 在构造时仅获得 `DEFAULT_ADMIN_ROLE`，不直接获得 `ADMIN_ROLE` / `OPERATOR_ROLE`）。
> 4. 部署 `DualPoolStakingAdmin(core, timelockGovernance, timelockSuper)`。
> 5. deployer 调用 `setUserModule` / `setAdminModule` / `setAdmin(facade, true)` / `setOperator(ops, true)`。
> 6. deployer 调用 `transferSuperAdmin(facade)`，原子交接 `DEFAULT_ADMIN_ROLE` 与 `Ownable owner`；此后 deployer 不再持有任何角色。
> 7. 参数（含 `feeRecipient`）一律经 48h Timelock → 门面 → Core 设置，不得在部署脚本里直接调用 Core 的 setter 绕过 Timelock。
>
> 生产部署必须显式配置治理/运维地址（非零且不等于 deployer），`feeRecipient` 必须显式等于清单国库，不默认保留部署钱包。部署脚本须断言最终角色图（deployer 无角色、门面持有 `ADMIN_ROLE` / `DEFAULT_ADMIN_ROLE` / owner、ops 持有 `OPERATOR_ROLE`）、48h/72h 延迟、两个模块地址和国库，不能只打印配置。旧 `PRODUCTION=true` 开关如保留，仅作为额外的环境检查，不作为角色交接的依据。

---

## 9. 边界场景分析汇总

| 场景 | 处理规则与底层逻辑 |
| --- | --- |
| **空池首笔注入** | 空池不释放奖励；首笔stake只结算旧区间并增加份额，不自动重排。需要新窗或重锚时由≥48h治理通过scheduleRewardsA/B或reanchorRewardsA/B按§4.5执行，速率及总排放受预算约束，不承诺用户实际APR上限。 |
| **巨鲸追加仓位** | 取 `max(oldUnlock, now+lockDuration)`。大额资金追加无法压缩原有解锁时间，强制遵守锁定期限。 |
| **WADP 与 Lock 差异** | 属故意设计：提现费率由 WADP 加权更新（平滑后退），而锁定周期受 `Rolling Lock` 约束全额延长。 |
| **CompoundB 与 Cap** | 复投仅豁免 `minStakeAmountB`；**业务 TVL cap 与 MAX_REWARD_SHARES_B 均强制执行**（v1.1.18）。超限整笔回滚，奖励保留供分池领取，不静默截断或核销。 |
| **Pause + Emergency** | 非Shutdown的Emergency紧急退出无视paused；Shutdown改用普通退出并同样无视paused，B仍按真实锁期和原Early/Mature规则。terminalRewardTime永久不变。 |
| **WithdrawB 罚金闭环** | Normal下Early Exit仅收本金罚金，**奖励保留**；罚金进入 `availableRewardsB`，不自动重排。Shutdown前期仍按原B退出规则；finalize满365天后旧仓位自然已超过锁期/费率年龄，终态不重排。 |
| **坏账期 Claim** | 普通claim在任一侧badDebt>0时阻断；forceClaimAll健康Normal仍支持足额跨池领取并逐池检查minClaim；坏账/Shutdown才保护各桶后部分支付，按A→B优先且逐池不得超过pending−badDebt；未付保留，付款不减badDebt，零支付回滚。 |
| **`bookedUserRewards` 对账** | 各池booked≤pending，仍有本金时差额含未settle债权。finalize无本金才可裁至booked；旁路仍有本金时完整保留pending，后续形成orphan只能在全部本金退出后再次按§7.4安全finalize，不能擅自裁剪；booked>pending必须修复，禁止强砍用户奖励。 |
| **过期窗滞留预算** | 先完整结算到min(effectiveTime,finish)，由≥48h治理通过reanchorRewardsA/B重锚；fund/兼容notify只加实收预算。ceilDiv选时长后须重新floor速率，旧leftover已含在available中，不重复相加。 |
| **WADP 取整** | `_updateWADP` 使用 **Ceil**，防止 floor 叠加导致提前进入低提现费档。 |
| **奖励预算不足** | 完整排放进入用户指数与保守pending，未出资部分记badDebt并告警；不得同时截断用户债权、又把短缺称为已确权坏账。 |
| **Bad Debt 期间复投** | 完整catch-up后检查两池badDebt，涵盖本次新增短缺，再决定能否将奖励转为本金。 |
| **僵尸残值死锁** | Shutdown满365天且无本金时可finalize；满1095天可放宽无本金条件，但必须保留本金与全部保留pending的真实资金，只扫min(bookResidual,balance−protected)，不能以超时剥夺用户债权。 |
| **防零罚金漏洞** | 若设置了 `penaltyFeeBP`（**仅 Pool B** Early Exit），则 `minEarlyExitAmountB` 必须满足计算出的罚金 $\ge 1 \text{ wei}$，防止利用整除截断零成本逃逸。 |
| **ERC777 绕过 CEI** | 不接受回调型资产；合约内无ERC1820探测；部署前对Core/Token的ERC1820链下核验仅辅助，不能证明没有用户账户hook。须审核实际transfer行为并保留共享重入锁，不使用EOA限制误杀多签/AA。 |

---

## 附录 A：关键公式汇总

| 公式用途 | 表达式说明 |
| --- | --- |
| **有效时间窗口** | Emergency/Shutdown取T=terminalRewardTime；否则T=paused?pausedAt:block.timestamp；tApplicable=min(T,periodFinishX)。锁仓/治理期限仍取真实时间。 |
| **时间差上限** | 先处理 $tApplicable\le lastUpdateTimeX$；每片 $deltaTime=\min(tApplicable-lastUpdateTimeX,MAX\_DELTA\_TIME)$，入口须完整catch-up |
| **收益指数更新** (防溢出) | Q=REWARD_PRECISION=1e45；accX += mulDiv(rateX×deltaTime,Q,totalStakedX)，强制0<S≤Q并通过整窗headroom检查。 |
| **用户已赚奖励** | Earned=mulDiv(userStakedX,accX−userRewardPaidX,REWARD_PRECISION)，最终向下取整；预览及快照使用同一尺度。 |
| **Rolling Lock** (大值覆盖) | $unlockTime=\max(oldUnlock,\text{block.timestamp}+lockDuration)$ |
| **WADP 费率计时** (防套利) | 先封顶 $T_{cap}=\max(T_{old},\,Now-FEE\_TIER\_2)$，再加权 $T_{new}=\left\lceil\frac{(Staked_{old} \times T_{cap})+(Amount_{new} \times Now)}{Staked_{old}+Amount_{new}}\right\rceil$（`_updateWADP`，Ceil，详见 §4.4）。例：持有 200 天的 100 枚追加 100 枚 → 封顶 180 天 → 加权后持有 90 天。 |
| **新奖励速率** (治理排期) | rate=floor(available/effectiveDuration)，要求0<rate≤cap，超cap回滚；duration==0使用pool.rewardDuration；显式/默认周期均1～365天。Operator fund/兼容notify不计算新rate，不把已含在available的leftover重复相加。 |
| **过期窗重锚** (≥48h治理) | 以T建立新窗；选定duration后rate=min(cap,floor(available/duration))，保证rate×duration≤available；小预算微排放例外按§4.5，stake/compound不触发。 |
| **活跃窗重排** (≥48h治理) | 先完整结算旧窗再按当前available排期；注资、首笔进池、复投、罚金回流、调拨均不隐式改变rate/finish。 |
| **停机 orphan** | $orphan_X=totalPending_X-bookedUserRewards_X$；无剩余质押 finalize 后 $totalPending_X \leftarrow bookedUserRewards_X$；deadlock bypass 仍有质押时不裁剪 $totalPending_X$ |
| **实际停机清扫上限** | sweep=min(bookResidual,balanceB−protectedB)，先require balanceB≥protectedB；protectedB=本金B+保留pendingA+保留pendingB。 |
| **部分领取** | 现金=max(balanceB−本金B−费用−available总额,0)；逐池实付≤pendingX−badDebtX；只核销实付，未付保留。 |
| **Early Exit 罚金（Pool B）** | $Penalty=\frac{Amount \times penaltyFeeBP}{10000}$ |
| **minEarlyExit 约束** (防零，Pool B) | penaltyFeeBP>0时minEarlyExitAmountB≥ceilDiv(BASIS_POINTS,penaltyFeeBP)；为0时不得执行除法，改罚金须联动校验。 |
| **TokenB不变量** | BalanceB+BadDebtA+BadDebtB≥本金B+pending总额+available总额+费用；付款、recover和finalize不得据此少留用户资金。 |
| **pending与取整** | Q=REWARD_PRECISION，0<S≤Q时q=floor(DQ/S)，ceil(Sq/Q)=D；足额pending加D、预算减D，取整差额留在pending作为orphan；不足时仍pending加完整D、badDebt加缺款。 |
| **奖励分片误差界** | 每正时间分片的指数阶段少分配<1 weiB，N片累计<N weiB；用户每次settle另有<1 weiB向下取整。不承诺微额奖励零相对误差。 |
| **新窗口指数容量** | H=floor((UINT_MAX−acc)/REWARD_PRECISION)，最终候选duration>0且rate≤floor(H/duration)；不足仅拒绝新排期，不重置指数或阻断已验证窗口退出。 |
| **最大速率约束** (上限保护) | $MAX\_REWARD\_RATE\_X=\frac{\text{maxTotalSupplyBForRewardRateCap} \times MAX\_APR\_BP}{10000 \times SECONDS\_PER\_YEAR}$（构造函数写入的 cap；**非** `notify` 时刻 `totalSupply()`） |
| **Excess TokenB 可回收量** | $Excess=BalanceB-(TotalStakedB+TotalPending_{A+B}+AvailableRewards_{A+B}+UnclaimedFeesB)$（与 §2.2 / §7.6、`recoverToken` 链上一致） |
| **Shutdown 有序退出检查** | 状态守卫见§7.1：Shutdown忽略paused，非Shutdown的Emergency使用紧急退出；B继续按原Early/Mature规则，锁期及费率年龄取真实时间。 |

---

## 10. 上线前风险假设与验收清单

本节列出合约无法单方面消除、但生产上线前必须由治理、运营、前端和监控共同承认并落实的风险假设。任何一项不满足，都应视为上线阻断项或降级上线项。

### 10.1 必须写入上线公告/审计范围的风险假设

| 假设 | 必须满足的上线条件 | 失效后的影响 |
| --- | --- | --- |
| **治理密钥安全** | Core的`DEFAULT_ADMIN_ROLE`与Ownable owner交接至治理门面；门面以不可变双Timelock鉴权，proposer/executor由已配置治理主体控制；模块替换、超级权限变更经≥72h超级路径。标准锁后续延迟变更的信任边界见§2.1.1。 | 可替换 delegatecall 模块或重配关键权限，等价于协议升级/接管风险。 |
| **模块地址有效性** | `setUserModule` / `setAdminModule` 目标地址必须为已部署合约，并在上线记录中保存 bytecode hash、源码版本、部署交易。 | delegatecall 到错误模块会导致入口异常、交易空执行或状态破坏。 |
| **Operator 多签安全与权限边界** | `OPERATOR_ROLE` 必须由多签合约持有（生产环境 ≥2-of-3，签名者地理与设备分散，硬件钱包存储）；`OPERATOR_ROLE` 仅用于pause、enableEmergencyMode及fund；不得同时持有Admin/Super权限，地址独立于治理门面；周期开启/取消/重排均≥48h。 | 多签被攻破（低概率）可暂停、进入紧急模式或注入异常奖励预算；缓解措施：多签阈值、签名者分散、硬件钱包、定期轮换、交易监控。 |
| **TokenA/TokenB 类型限制** | TokenB必须18 decimals；不支持rebasing/reflection、发送方额外扣税、黑名单、恶意balanceOf、回调或可阻断转账资产；ERC1820链下核验不足以替代Token行为审查。 | 不变量、真实入账、奖励分配或退出路径可能失真或被阻断。 |
| **奖励数值范围** | REWARD_PRECISION、原始总份额硬上限、整窗headroom及索引预览尺度须一起实现；原始单位上限按Token decimals换算披露，业务cap及复投豁免不能绕过。 | 只提高精度而无硬边界仍可能奖励归零；缺少容量检查可能在本金下降后溢出并阻断结算；旧尺度模块不能混用。 |
| **FOT TokenB 出账税费由用户承担** | 前端与公告必须展示合约转出 gross、用户预计到手 net、最大税费保护 `maxTransferFeeBP`；链上账本按 gross 核销。 | 用户实际到账少于 claim/withdraw 账面金额，属于代币税费经济结果而非协议补贴项。 |
| **长时间无人交互的奖励结算** | 修改份额/预算、领取、排期、偿债和finalize前按相关池完整catch-up；公开crank全状态可用。pause、enableEmergencyMode及shutdown激活只设状态/冻结点，不能要求成功计提或Token查询。 | 旧周期奖励可能被新用户分走、重复排期、跳过确权或产生非预期坏账。 |
| **BadDebt 修复路径资金来源** | 付款人固定为调用门面immutable timelockGovernance绑定的48h Timelock，持币直接授权Core；Core验证绑定后单跳拉款按实收核销，不能任填用户或从空门面拉款。 | 坏账无法修复，`recoverToken`、预算调拨等依赖无坏账的治理操作被永久阻断。 |
| **BadDebt 为理论兜底（决策 L-4）** | 坏账仅在"已承诺排放 > 可用预算"时产生。排期须预留整窗预算（`rate × duration ≤ availableRewards`），每次计提预算与剩余承诺同步扣减，`rebalanceBudgets` 仅能移出超出剩余承诺的闲置预算，重锚按预算向下取整，排放速度与 TVL 无关。故正常操作下 `availableRewards ≥ rewardRate × (periodFinish − lastUpdateTime)` 恒成立，坏账不可达；该性质由不变量 `invariant_noBadDebtAndScheduleFunded`（2000 轮 × 150 步）持续验证。坏账相关逻辑（`resolveBadDebt`、`forceClaimAll` 降级兑付、坏账时阻断领奖/救回/调拨/finalize）保留为防御性兜底。 | 若未来代码修改破坏上述不变式，兜底逻辑保证本金不受影响、奖励按 §10.1 L-2 规则降级处理；任何新增的预算移动或排期入口都必须维持该不变式，并补充对应不变量测试。 |
| **Shutdown 终态语义** | finalize前两池完整计提且badDebt=0；无本金才可裁pending至booked。旁路仍有本金时完整保留pending及其真实资金，清扫受账面残值与实际可支付额双限；后续orphan须待全本金退出后按同一安全条件再次finalize。 | 若前端/公告仍按“一律清扫 orphan”解释，会误导留仓用户对可领取奖励的预期。 |
| **Emergency 期间奖励暂停领取** | 必须披露：Emergency 关闭全部普通奖励领取，已无本金但仍有奖励的用户也须等待。治理可经 ≥48h Timelock 转入 Shutdown；若治理未执行，满 `EMERGENCY_MAX_DURATION`（7 天）后**任何人**可调用 `timeoutShutdown()` 推进停机，随后按既有规则领取。 | 用户需等待最长 7 天；不能将 Emergency 宣传为可即时领取全部资产的模式。 |
| **forceClaimAll 降级兑付（先到先得，决策 L-2）** | 健康状态下跨池足额领取，逐池满足 minClaim（（**暂停满 72h（`>=`）起豁免 minClaim，仍为足额支付；冷却仍生效，见 §7.2 规范表**））。**仅在存在坏账或 Shutdown 时**按当前可用余额部分兑付，A→B 优先，**先发起者先得，不按全体用户等比例分配**。可用余额已先扣除全部本金、手续费与预算（`reserved`），**本金不受影响**；未兑付部分保留为用户债权，`resolveBadDebt` 补足后可继续领取；零支付回滚。等比例分配需全体用户快照，复杂度与 gas 不可接受，不予采用。 | 存在挤兑激励：出现坏账时用户可能争相领取，后发起者可能暂时领不到。前端须在 `badDebt > 0` 时提示"当前为部分兑付、先到先得，未领部分保留，待补足后可领"；不得宣传为全协议等比例赔付。 |
| **MAX_REWARD_RATE 宽松（决策 L-3）** | 上限由部署时的 TokenB 最大供应量 × 200% 年化推导，**不约束正常经济参数**，仅防数量级误填。未采用按 TVL 推导（空池时无法排期、质押量变化即失效、可被临时存入操纵）或可调上限（扩大治理权力，与 §3.1 冲突）。 | 治理可在预算范围内设置很高的短期发放速度（最短 `MIN_REWARD_DURATION` 内发完）；依赖 48h Timelock 让社区提前审查排期参数。前端与监控须展示排期对应的年化。 |
| **链下监控依赖** | 订阅事件：InsufficientBudget、BadDebtResolved*、OutboundTransfer，以及 pause、emergency、shutdown 相关事件； | 定时读状态：用上面的公式比较 actual 和 required，同时看 badDebt、rewardRate、availableRewards；查失败交易：重点盯回滚原因是 InvariantViolation、DebtExceedsPending、BookedRewardsExceedPending 的交易 |

### 10.2 上线前必须调整/确认的实现项

1. **全入口 catch-up 规则**
   stake/fund/分池withdraw/取消排期结算对应池；**claimA/claimB 计提两池、settle 目标池**（跨池 badDebt 守卫要求两池都先计提，见 §5.4）；schedule/reanchor、compound、forceClaimAll、rebalance、resolve、claimFees和finalize结算两池；Emergency A 退出结算 A、计提 B，Emergency B 结算 B。Normal/Shutdown A退本不依赖B计提。活跃/过期均完整推进至各自min(effectiveTime,finish)，分片不足先公开crank；防御开关及shutdown激活不依赖计提，recover按完整账面保护excess（**TokenB 路径先结算两池、TokenA 路径不结算，且不设状态守卫**，见§7.6）。

2. **活跃预算不可直接搬走**
   两池先完整结算，无badDebt；只能搬走source.available−rate×max(finish−effectiveTime,0)之外的预算。需搬走未来承诺时，≥48h治理先显式取消旧周期再调拨；调入、fund、罚金回流均不自动重排。**`cancelRewardSchedule` 不在 badDebt 阻断列表中**——cancel 是"紧急止血"类操作，只改 rate/periodFinish/lastUpdateTime，不移动任何资金，坏债时应当优先可用；具体语义见 §6.2。

3. **FOT 出账可观测性**
   出账路径必须记录 gross 与 net，用户承担税费，但协议必须让前端和索引器能证明差额来自 Token 税费，而不是协议少付。

4. **坏账修复生产路径**
   按§7.5用调用门面immutable绑定校验真实48h Timelock payer、直接授权Core及单跳实收核销；验证任意用户payer拒绝，补款不重复增加pending、余款不自动重排。真实资金/调用路径测试不能用mock身份替代。

5. **模块升级校验**
   模块setter链上强制非零且code.length>0；布局兼容、bytecode hash、selector、直接调用拒绝和角色延迟须审查/测试。部署断言不能替代链上地址检查，代码存在也不能证明语义或布局安全。

6. **前端风险展示**
   claim/withdraw/forceClaimAll 需展示 FOT gross/net、坏账下 partial payout、停机/紧急模式状态、Timelock 延迟、Operator 热权限说明，以及§7.3的Emergency奖励冻结与治理转Shutdown依赖，不得只展示理想到账金额。

### 10.3 生产监控阈值

| 指标 | 触发动作 |
| --- | --- |
| `badDebtA > 0` 或 `badDebtB > 0` | 立即阻断 TokenB recover/rebalance 操作；准备 `resolveBadDebt`。**补足越快，`forceClaimAll` 先到先得的挤兑窗口越短（决策 L-2）。** |
| `balanceB + badDebt < requiredB`或本金实物不足（由定时读取发现，不依赖事件） | 触发 P0 告警，优先 pause，再评估 emergency。 |
| `effectiveTime > periodFinish` 且 `availableRewards > 0` | 标记stale schedule；相关入口先完整catch-up，由≥48h治理按预算约束重锚，用户/Operator不得隐式重排。 |
| `rewardRate == 0 && availableRewards > 0 && periodFinish > effectiveTime` | 检查是否为治理取消/终态保留预算；需要新周期时由≥48h治理处理，不自动重启。 |
| 新排期或重锚后的年化（`rewardRate × 一年秒数 ÷ totalStaked`）显著高于预期 | 在 48h Timelock 执行前复核排期参数，确认时长与预算未误填；必要时取消提案（决策 L-3）。 |
| `OutboundTransfer.grossAmount > netReceived` | 前端/索引器展示 FOT 税费，若超过 `maxTransferFeeBP` 应回滚或告警。 |
| pause 超过 `UNPAUSE_COOLDOWN` | 检查 catch-up 完整性后才允许治理 unpause。 |


### 10.4 实现状态与验收清单

本节的”规范已修订”不等于”实现已通过”。实现证据以测试文件（`test/*.t.sol`）、审计 PoC 回归结果及部署验证为准。

| 项目 | 文档目标 | 当前状态 / 验收要求 |
| --- | --- | --- |
| F01 奖励取整 | §4.1/§4.2：每步保守预留，完整累计债权有覆盖 | ✅ **已实现**；`DualPoolRewardEngine._accrueSlice` 中指数增量 `deltaAcc` 向下取整（不超发），`totalPending` 预留按 `Math.Rounding.Ceil` 向上取整（保守覆盖债权）；测试验证 3 wei 质押、1 wei/秒场景 |
| F02 窗口重锚（活跃/过期） | §4.5：仅治理重锚，最终rate×duration不得超过预算 | ✅ **已实现**；`DualPoolAdminModule.reanchorRewards` 覆盖活跃/过期/微排放分支；`NoRewardBudget` 回滚已实现；超cap clamp 时发出 `RewardRateCapped`（评审 N3，测试 `testReanchorCapsLargeBudgetAndEmitsRewardRateCapped`） |
| F03 暂停时钟 | §4.1/§4.5/§7.2：冻结时间、活跃窗口平移一次 | ✅ **已实现**；`unpause()` 中 `_restorePoolClock` 平移活跃窗口；暂停中 `fundRewards` 回滚（状态守卫） |
| 长闲置与补款 | 活跃/过期完整catch-up；完整确权后补款不重复加pending | ✅ **已实现**；`_advanceGlobal` 支持 MAX_CATCHUP_ITERATIONS 分片；`resolveBadDebt` 补款不增加 pending |
| F04 退出状态机 | §5/§7：Emergency与Shutdown退出守卫一致且可达 | ✅ **已实现**；`withdrawA/B`、`emergencyWithdrawA/B` 状态守卫与 PRD 一致；Shutdown 下忽略 `paused` |
| F05 部分支付 | §5.4：只核销实付、余款保留 | ✅ **已实现**；`forceClaimAll` 在坏账/Shutdown 下按 `liquid` 部分兑付，零支付回滚 |
| F06 停机清扫 | §7.4：账面残值与物理资金双上限 | ✅ **已实现**；`forceShutdownFinalize` 保护 `protectedB`，`OrphanTrimmed` 事件已实现 |
| F07 没收核销 | ~~§5.5：未出资债权不变可用预算~~ | ❌ **已废弃**（v1.2）：`_forfeitRewards` 已移除，紧急退出不再没收奖励 |
| F08 资产准入/FOT | §4.6/§7.6：gross核销，净入账/出账及sender扣款受检 | ✅ **已实现**；`stakeA/B`、`fundRewards` 测量入账；出账使用 `_transferGross`；sender 扣款校验已实现 |
| F09 热权限/治理 | §2/§6：Operator只注资，排期≥48h | ✅ **已实现**；`fundRewards` 只增加 `availableRewards` 不重排；`scheduleRewards` 需 ADMIN_ROLE（≥48h Timelock） |
| F10 偿债与部署 | §7.5/§8.2：门面immutable绑定真实payer、显式国库及完整交接 | ✅ **已实现**；`DualPoolStakingAdmin.resolveBadDebt` 固定传入 `timelockGovernance` 作为 payer |
| F11 全套验收 | 原失败回归恢复，无skip掩盖 | ✅ **已实现**；测试套件见 `test/` 目录 |
| F12 结算频率与精度 | §3.1/§4.1/§4.2：奖励专用Q、硬份额上限、绝对误差界 | ✅ **已实现**；`REWARD_PRECISION = 1e45`，`MAX_REWARD_SHARES_A/B = 1e45` |
| F13 指数容量与尺度 | §4.5：整窗headroom、旧尺度迁移边界 | ✅ **已实现**；`scheduleRewards` / `reanchorRewards` 按整窗校验 `newRate ≤ (type(uint256).max − acc) / REWARD_PRECISION / duration`，否则回滚 `RewardIndexCapacity`；边界测试已补齐 |
| 审计 PoC 1–8 | `test/AuditRegression.t.sol`：模块存储冲突、暂停冻结退出、Operator 触发 emergency（奖励不再没收）、Shutdown 免罚金、部分提前退出奖励保留、手续费向上取整、WADP 资历封顶、compoundB 尊重 TVL cap | #1 ✅ **已关闭**：`DualPoolBase` 统一存储根 + CI 规则 A/B，回归测试 `test/ModuleStorage.t.sol`。#2 ✅ **已关闭**：暂停超时退出（72h）+ 再暂停冷却（48h）+ 超时免罚金。#3 ✅ **已关闭**：紧急退出不再没收奖励 + `timeoutShutdown` 7天后任何人可推进停机。#4 ✅ **已关闭**：Shutdown 免罚金/免手续费/免没收（单调性原则 §7.4）。#5 ✅ **已关闭**：Early Exit 不没收奖励（§5.3.2）。#6 ✅ **已关闭**：手续费与罚金改为 `Math.Rounding.Ceil` 向上取整。#7 ✅ **已关闭**：WADP 旧起点封顶（§4.4）。#8 ✅ **已关闭**：CompoundB 新增业务 TVL cap 检查（§5.4 v1.1.18）。 |
| 历史状态 | 修订算法不能替代历史对账 | 本项目为全新部署，无历史状态需迁移 |

**当前实现状态：** F01–F13 均已实现并通过测试（F07 已废弃）；审计 PoC #1–#8 全部关闭。实现代码位于 `src/core/` 目录，测试覆盖 `test/` 目录。保留原有双池、模块化、FOT、BadDebt、WADP、锁仓及费用范围。

**生产就绪条件：** ✅F11/F13 边界测试通过；✅完整测试套件无失败；独立安全审计完成；部署清单（§10.5）全部核对通过。

### 10.5 生产部署安全检查清单

本节为生产环境上线前的强制检查项，任何一项不满足都视为上线阻断项。

#### Operator 配置

- [ ] Operator 地址必须是多签合约（如 Gnosis Safe），禁止单签 EOA / 热钱包
- [ ] 多签阈值至少 2-of-3（推荐 3-of-5）
- [ ] 签名者地理分散（不同城市/国家，防止区域性风险）
- [ ] 签名者设备安全（硬件钱包存储私钥）
- [ ] 有签名者丢失/损坏的恢复流程（文档化并测试过）
- [ ] Operator 多签不能同时持有 `ADMIN_ROLE` 或 `DEFAULT_ADMIN_ROLE`
- [ ] Operator 地址与治理门面地址完全独立
- [ ] 治理多签与运维多签的签名者集合独立（重叠比例上限已在治理章程中定义并核对）

#### Admin 配置

- [ ] Admin 地址是治理门面（`DualPoolStakingAdmin`）
- [ ] 治理门面由 `TimelockController` 控制（常规 48h 延迟）
- [ ] 48h Timelock 构造时 `admin == address(0)`（self-administration）；临时 admin 已全部 renounce
- [ ] 链上断言 48h Timelock `hasRole(DEFAULT_ADMIN_ROLE, 锁自身)` 且 deployer/临时 admin 均为 `false`；持有者全集由 `RoleGranted`/`RoleRevoked` 事件日志重建并归档（OZ Timelock 不可枚举）
- [ ] 链上断言 48h Timelock `minDelay >= 48 hours`
- [ ] Timelock 的 `proposer` / `executor` 由安全的治理多签控制
- [ ] Timelock 的 `canceller` 拆分策略已文档化并在链上核对（OZ 构造默认把 proposer 同时授予 `CANCELLER_ROLE`，如需独立 guardian 须 revoke 后单独授予）
- [ ] `EXECUTOR_ROLE` 配置能保证 liveness（授予 `address(0)` 开放执行，或独立 keeper；不得留空）
- [ ] 治理门面构造参数满足 §2.1.1：`core` / `timelockGovernance` / `timelockSuper` 均非零、互不相等、均有代码
- [ ] `TimelockController` 的 `proposer` / `executor` 地址已在上线文档中列明并与多签配置核对

#### DEFAULT_ADMIN 配置

- [ ] `DEFAULT_ADMIN_ROLE` 是超级治理门面
- [ ] 由 `TimelockController` 控制（超级 72h 延迟）
- [ ] 72h Timelock 构造时 `admin == address(0)`（self-administration）；临时 admin 已全部 renounce
- [ ] 链上断言 72h Timelock `hasRole(DEFAULT_ADMIN_ROLE, 锁自身)` 且 deployer/临时 admin 均为 `false`；事件日志重建核对（同上）
- [ ] 链上断言 72h Timelock `minDelay >= 72 hours`
- [ ] 链上断言 Core `currentAdmin() == 治理门面` 且 `hasRole(ADMIN_ROLE, 治理门面)`（代码强制单例，见 §2.1.1 第 10 条）
- [ ] 链上断言 Core `hasRole(DEFAULT_ADMIN_ROLE, 治理门面)` 且 deployer 为 `false`（`transferSuperAdmin` 原子交接保证单例）
- [ ] Core `owner() == 治理门面`，且不存在 pending owner（如用 two-step transfer）
- [ ] 部署后转移所有权，deployer 撤销所有角色（`DEFAULT_ADMIN_ROLE`、`ADMIN_ROLE`、`Ownable` owner）
- [ ] `DualPoolStakingAdmin` 的 `core` / `timelockGovernance` / `timelockSuper` 均为 immutable 且与链上配置一致

#### 模块配置

- [ ] `adminModule` 指向已部署的 `DualPoolAdminModule` 合约
- [ ] `userModule` 指向已部署的 `DualPoolUserModule` 合约
- [ ] 模块 bytecode hash 记录在上线文档
- [ ] 模块源码版本与审计版本一致

#### 参数配置

- [ ] `feeRecipient` 等于清单国库地址（不是 deployer 或默认值）
- [ ] `lockDuration`、`penaltyFeeBP`、`withdrawFeeBP`、`midTermFeeBP` 等参数符合业务需求
- [ ] `maxTransferFeeBP` 覆盖 TokenB 的实际税费上限
- [ ] `maxTVLCap`、`minStakeAmount` 等池参数已设置

#### Token 验证

- [ ] TokenA / TokenB 已审查（非 rebasing、reflection、黑名单、ERC777 hook）
- [ ] TokenB decimals == 18
- [ ] TokenA / TokenB 的转账行为已测试（标准转账、FOT 转账）

#### 监控与告警

- [ ] 链上监控覆盖所有关键事件（`Paused`、`EmergencyModeActivated`、`RewardsFunded` 等）
- [ ] `badDebtA > 0` 或 `badDebtB > 0` 触发 P0 告警
- [ ] `balanceB + badDebt < requiredB` 触发 P0 告警
- [ ] Operator 多签交易实时监控
- [ ] Core 角色事件：`RoleGranted` / `RoleRevoked`、`UserModuleUpdated` / `AdminModuleUpdated` / `SuperAdminTransferred` 触发告警
- [ ] 两个 Timelock：`CallScheduled` / `CallExecuted` / `Cancelled` / `MinDelayChange` 触发告警
- [ ] 门面：`FacadeExecuted` 按 `timelock` 索引，区分 48h / 72h 来源；**注意：revert 路径下 `FacadeExecuted` 不会落链**，失败意图须通过两把 Timelock 的 `CallScheduled(target == facade)` + 缺失的 `CallExecuted` / `CallCancelled` 组合识别（与 §8.1 "失败意图的追踪路径" 对齐）
- [ ] 每一笔 `TokenRecovered` 触发告警，并核对 `to` 与治理提案一致（§7.6，决策 L-1）
- [ ] 同一交易内同池 `RewardScheduleCancelled` 紧接 `RewardScheduled` 的组合触发告警（§6.2 同 batch 边界）
- [ ] 定时任务按 §10.3 公式读取 actual / required，actual < required 时发 P0 告警
- [ ] 失败交易监控：按错误选择器识别 InvariantViolation 等三个覆盖类错误并告警

#### 文档与公告

- [ ] 用户公告披露：FOT 税费由用户承担、Emergency 奖励冻结、Shutdown 清算规则
- [ ] 前端展示：gross/net 金额、紧急模式状态、Timelock 延迟
- [ ] 审计范围明确：覆盖所有入口、角色权限、资金路径
- [ ] 上线文档写明以下治理决策：① 超级锁是否可调用常规 wrapper（§2.1.1 第 9 条）；② `cancel + schedule` 同 batch 的治理策略（§6.2）；③ `recoverToken` 收款地址不限制的理由与监控方案（§7.6，决策 L-1）；④ proposer / canceller 拆分方案；⑤ executor liveness 选择；⑥ 活跃窗重锚的用户影响（可降速、微排放会提前结束窗口），前端须展示重锚后的 rate 与新的 `periodFinish`（§4.5 / §6.2）；⑦ `forceShutdownFinalize` 不是关闭合约：用户仍可退本金、领保留奖励，前端不得显示"已关闭/不可提现"（§7.4）

#### 最终验证

- [ ] 完整 `forge test` 通过（无 skip、无 failure）
- [ ] 主网 fork 测试通过（真实 Token、真实治理调用链）
- [ ] 部署脚本断言最终角色图（deployer 无角色、门面持有 `ADMIN_ROLE` / `DEFAULT_ADMIN_ROLE` / owner、Operator 多签持有 `OPERATOR_ROLE`）
- [ ] 部署脚本断言所有参数、模块地址、国库地址
- [ ] 部署脚本链上断言门面持有 ADMIN_ROLE / DEFAULT_ADMIN_ROLE，且部署者与运维均不持有；"单一持有者"由代码保证（grantRole 等已禁用、setAdmin 替换式授予、transferSuperAdmin 原子交接）
- [ ] 门面权限矩阵测试：非 Timelock 地址调用任何 wrapper 必须 revert；48h 锁调用 72h wrapper 必须 revert；72h 锁对常规 wrapper 的行为符合 §2.1.1 第 9 条的上线决策
- [ ] 门面 ABI 中不存在通用任意调用入口（静态检查）
- [ ] 独立审计完成（如适用）
