import { describe, expect, it } from "vitest";
import { MAX_DELTA_TIME, REWARD_PRECISION, previewRewards, type PoolInfo, type UserInfo } from "../protocol";

const DAY = 86_400n;

function pool(over: Partial<PoolInfo>): PoolInfo {
  return {
    stakingToken: "0x0000000000000000000000000000000000000000",
    totalStaked: 0n,
    rewardRate: 0n,
    lastUpdateTime: 0n,
    accRewardPerToken: 0n,
    availableRewards: 0n,
    periodFinish: 0n,
    badDebt: 0n,
    totalPending: 0n,
    bookedUserRewards: 0n,
    maxTVLCap: 0n,
    minStakeAmount: 0n,
    rewardDuration: 0n,
    ...over,
  };
}

const user = (staked: bigint): UserInfo => ({ staked, rewards: 0n, rewardPaid: 0n });

describe("previewRewards（评审 T9：按 30 天分段取整）", () => {
  // 老师给的例子：质押 7、经过 35 天、速率 1。
  // 合约分两段：30 天 + 5 天，每段 floor(rate*dt*Q/S)，结果 3,023,999；
  // 整段一次算是 35*86400 = 3,024,000，会多 1。
  it("质押 7、35 天、速率 1 → 3,023,999（与合约 _accrueSlice 一致）", () => {
    const p = pool({ totalStaked: 7n, rewardRate: 1n, periodFinish: 365n * DAY });
    expect(previewRewards(p, user(7n), 35n * DAY)).toBe(3_023_999n);
  });

  it("逐段手算结果与 previewRewards 一致", () => {
    const S = 7n;
    const slice = (dt: bigint) => (1n * dt * REWARD_PRECISION) / S;
    const acc = slice(MAX_DELTA_TIME) + slice(5n * DAY);
    const expected = (S * acc) / REWARD_PRECISION;
    const unsliced = (S * ((35n * DAY * REWARD_PRECISION) / S)) / REWARD_PRECISION;
    expect(expected).toBe(3_023_999n);
    expect(unsliced).toBe(3_024_000n);
  });

  it("不足 30 天只算一段，结果与整段相同", () => {
    const p = pool({ totalStaked: 7n, rewardRate: 1n, periodFinish: 365n * DAY });
    expect(previewRewards(p, user(7n), 20n * DAY)).toBe((7n * ((20n * DAY * REWARD_PRECISION) / 7n)) / REWARD_PRECISION);
  });

  it("超过 periodFinish 的时间不计奖励", () => {
    const p = pool({ totalStaked: 7n, rewardRate: 1n, periodFinish: 35n * DAY });
    expect(previewRewards(p, user(7n), 100n * DAY)).toBe(3_023_999n);
  });

  it("从 lastUpdateTime 续算，并加上已确权的 rewards", () => {
    const S = 7n;
    const acc0 = (1n * MAX_DELTA_TIME * REWARD_PRECISION) / S; // 前 30 天已结算进指数
    const p = pool({
      totalStaked: S,
      rewardRate: 1n,
      lastUpdateTime: MAX_DELTA_TIME,
      accRewardPerToken: acc0,
      periodFinish: 365n * DAY,
    });
    const u: UserInfo = { staked: S, rewards: 10n, rewardPaid: 0n };
    expect(previewRewards(p, u, 35n * DAY)).toBe(10n + 3_023_999n);
  });

  it("池子为空时不累加指数", () => {
    const p = pool({ totalStaked: 0n, rewardRate: 1n, periodFinish: 365n * DAY });
    expect(previewRewards(p, user(0n), 35n * DAY)).toBe(0n);
  });
});
