/**
 * 前端对合约规则的镜像：状态判断、奖励预估、提取费用预估。
 * 只用于展示和提前提示，最终以链上执行结果为准（交易前会先 simulate）。
 */

export const REWARD_PRECISION = 10n ** 45n;
export const BASIS_POINTS = 10_000n;
export const SECONDS_PER_YEAR = 31_536_000n;

export type PoolInfo = {
  stakingToken: `0x${string}`;
  totalStaked: bigint;
  rewardRate: bigint;
  lastUpdateTime: bigint;
  accRewardPerToken: bigint;
  availableRewards: bigint;
  periodFinish: bigint;
  badDebt: bigint;
  totalPending: bigint;
  bookedUserRewards: bigint;
  maxTVLCap: bigint;
  minStakeAmount: bigint;
  rewardDuration: bigint;
};

export type UserInfo = { staked: bigint; rewards: bigint; rewardPaid: bigint };

export type ProtocolPhase = "normal" | "paused" | "pauseExpired" | "emergency" | "shutdown";

export type ProtocolState = {
  paused: boolean;
  emergencyMode: boolean;
  shutdownMode: boolean;
  shutdownFinalized: boolean;
  pausedAt: bigint;
  emergencyAt: bigint;
  terminalRewardTime: bigint;
  maxPauseDuration: bigint;
  emergencyMaxDuration: bigint;
};

/** 与合约一致：Shutdown 优先，其次 Emergency，再判断暂停是否超过 72h。 */
export function phaseOf(s: ProtocolState, now: bigint): ProtocolPhase {
  if (s.shutdownMode) return "shutdown";
  if (s.emergencyMode) return "emergency";
  if (s.paused) return now >= s.pausedAt + s.maxPauseDuration ? "pauseExpired" : "paused";
  return "normal";
}

/** 合约 _effectiveTime：终态冻结在 terminalRewardTime，暂停冻结在 pausedAt。 */
export function effectiveTime(s: ProtocolState, now: bigint): bigint {
  if (s.emergencyMode || s.shutdownMode) return s.terminalRewardTime;
  return s.paused ? s.pausedAt : now;
}

/** 预估用户当前奖励 = 已确权 rewards + 按最新指数计算的未结算部分。 */
export function previewRewards(pool: PoolInfo, user: UserInfo, effTime: bigint): bigint {
  let acc = pool.accRewardPerToken;
  const target = effTime < pool.periodFinish ? effTime : pool.periodFinish;
  if (target > pool.lastUpdateTime && pool.totalStaked > 0n) {
    const deltaReward = pool.rewardRate * (target - pool.lastUpdateTime);
    acc += (deltaReward * REWARD_PRECISION) / pool.totalStaked;
  }
  const pending = (user.staked * (acc - user.rewardPaid)) / REWARD_PRECISION;
  return user.rewards + pending;
}

/** 窗口是否仍在发放奖励。 */
export function isEmitting(pool: PoolInfo, effTime: bigint): boolean {
  return pool.rewardRate > 0n && pool.periodFinish > effTime;
}

export type FeeParams = {
  penaltyFeeBP: bigint;
  withdrawFeeBP: bigint;
  midTermFeeBP: bigint;
  feeTier1: bigint;
  feeTier2: bigint;
};

const ceilDiv = (a: bigint, b: bigint) => (a + b - 1n) / b;

/** Pool B 提取费用预估，对应 withdrawB 的分支（手续费与罚金均向上取整）。 */
export function previewWithdrawB(
  amount: bigint,
  fees: FeeParams,
  unlockTime: bigint,
  stakeTs: bigint,
  now: bigint,
  feeExempt: boolean,
): { fee: bigint; net: bigint; kind: "exempt" | "early" | "fee" | "free"; bp: bigint } {
  if (feeExempt) return { fee: 0n, net: amount, kind: "exempt", bp: 0n };
  if (now < unlockTime) {
    const fee = ceilDiv(amount * fees.penaltyFeeBP, BASIS_POINTS);
    return { fee, net: amount - fee, kind: "early", bp: fees.penaltyFeeBP };
  }
  const holding = stakeTs > 0n && now > stakeTs ? now - stakeTs : 0n;
  const bp = holding < fees.feeTier1 ? fees.withdrawFeeBP : holding < fees.feeTier2 ? fees.midTermFeeBP : 0n;
  const fee = ceilDiv(amount * bp, BASIS_POINTS);
  return { fee, net: amount - fee, kind: bp === 0n ? "free" : "fee", bp };
}
