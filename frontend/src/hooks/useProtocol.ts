"use client";

import { erc20Abi, zeroAddress, type Address } from "viem";
import { useAccount, useReadContracts } from "wagmi";
import { core, coreAddress, POOL } from "@/config/contracts";
import type { PoolInfo, ProtocolState, UserInfo } from "@/lib/protocol";

const REFRESH_MS = 4000;

/** 协议全局数据：两个池子、状态标志、费用参数、常量。一次 multicall 读完。 */
function useGlobal() {
  const c = core!;
  return useReadContracts({
    allowFailure: false,
    contracts: [
      { ...c, functionName: "getPool", args: [POOL.A] },
      { ...c, functionName: "getPool", args: [POOL.B] },
      { ...c, functionName: "paused" },
      { ...c, functionName: "emergencyMode" },
      { ...c, functionName: "shutdownMode" },
      { ...c, functionName: "shutdownFinalized" },
      { ...c, functionName: "pausedAt" },
      { ...c, functionName: "emergencyAt" },
      { ...c, functionName: "terminalRewardTime" },
      { ...c, functionName: "MAX_PAUSE_DURATION" },
      { ...c, functionName: "EMERGENCY_MAX_DURATION" },
      { ...c, functionName: "CLAIM_COOLDOWN" },
      { ...c, functionName: "FEE_TIER_1" },
      { ...c, functionName: "FEE_TIER_2" },
      { ...c, functionName: "lockDuration" },
      { ...c, functionName: "penaltyFeeBP" },
      { ...c, functionName: "withdrawFeeBP" },
      { ...c, functionName: "midTermFeeBP" },
      { ...c, functionName: "minEarlyExitAmountB" },
      { ...c, functionName: "minClaimAmount" },
      { ...c, functionName: "shutdownAt" },
      { ...c, functionName: "maxTransferFeeBP" },
    ],
    query: { enabled: !!core, refetchInterval: REFRESH_MS, placeholderData: (prev) => prev },
  });
}

/** 两个代币的元数据，以及当前用户的余额与授权。 */
function useTokens(tokenA?: Address, tokenB?: Address, user?: Address) {
  const owner = user ?? zeroAddress;
  const spender = coreAddress ?? zeroAddress;
  const token = (address?: Address) => ({ address: address ?? zeroAddress, abi: erc20Abi });
  return useReadContracts({
    allowFailure: false,
    contracts: [
      { ...token(tokenA), functionName: "symbol" },
      { ...token(tokenA), functionName: "decimals" },
      { ...token(tokenA), functionName: "balanceOf", args: [owner] },
      { ...token(tokenA), functionName: "allowance", args: [owner, spender] },
      { ...token(tokenB), functionName: "symbol" },
      { ...token(tokenB), functionName: "decimals" },
      { ...token(tokenB), functionName: "balanceOf", args: [owner] },
      { ...token(tokenB), functionName: "allowance", args: [owner, spender] },
      { ...token(tokenB), functionName: "balanceOf", args: [spender] },
    ],
    query: { enabled: !!tokenA && !!tokenB, refetchInterval: REFRESH_MS, placeholderData: (prev) => prev },
  });
}

/** 当前用户在两个池子的仓位。 */
function useUser(user?: Address) {
  const c = core!;
  const u = user ?? zeroAddress;
  return useReadContracts({
    allowFailure: false,
    contracts: [
      { ...c, functionName: "userInfoA", args: [u] },
      { ...c, functionName: "userInfoB", args: [u] },
      { ...c, functionName: "unlockTimeB", args: [u] },
      { ...c, functionName: "stakeTimestampB", args: [u] },
      { ...c, functionName: "lastClaimTime", args: [u] },
    ],
    query: { enabled: !!core && !!user, refetchInterval: REFRESH_MS, placeholderData: (prev) => prev },
  });
}

export type TokenMeta = { address: Address; symbol: string; decimals: number; balance: bigint; allowance: bigint };

export type Protocol = {
  poolA: PoolInfo;
  poolB: PoolInfo;
  state: ProtocolState;
  shutdownAt: bigint;
  claimCooldown: bigint;
  fees: { penaltyFeeBP: bigint; withdrawFeeBP: bigint; midTermFeeBP: bigint; feeTier1: bigint; feeTier2: bigint };
  lockDuration: bigint;
  minEarlyExitAmountB: bigint;
  /** 代币转账税上限（BP），0 表示不允许转账税 */
  maxTransferFeeBP: bigint;
  minClaimAmount: bigint;
  tokenA: TokenMeta;
  tokenB: TokenMeta;
  coreBalanceB: bigint;
  user?: {
    a: UserInfo;
    b: UserInfo;
    unlockTimeB: bigint;
    stakeTimestampB: bigint;
    lastClaimTime: bigint;
  };
};

const toUser = ([staked, rewards, rewardPaid]: readonly [bigint, bigint, bigint]): UserInfo => ({
  staked,
  rewards,
  rewardPaid,
});

export function useProtocol(): { data?: Protocol; isLoading: boolean; error: Error | null } {
  const { address } = useAccount();
  const g = useGlobal();
  const t = useTokens(g.data?.[0].stakingToken, g.data?.[1].stakingToken, address);
  const u = useUser(address);

  if (!g.data || !t.data) {
    return { isLoading: g.isLoading || t.isLoading, error: (g.error ?? t.error) as Error | null };
  }

  const [poolA, poolB, paused, emergencyMode, shutdownMode, shutdownFinalized, pausedAt, emergencyAt] = g.data;
  const [terminalRewardTime, maxPauseDuration, emergencyMaxDuration, claimCooldown, feeTier1, feeTier2] =
    g.data.slice(8, 14) as bigint[];
  const [lockDuration, penaltyFeeBP, withdrawFeeBP, midTermFeeBP, minEarlyExitAmountB, minClaimAmount, shutdownAt, maxTransferFeeBP] =
    g.data.slice(14) as bigint[];
  const [symA, decA, balA, allowA, symB, decB, balB, allowB, coreBalanceB] = t.data;

  return {
    isLoading: false,
    error: null,
    data: {
      poolA,
      poolB,
      state: {
        paused,
        emergencyMode,
        shutdownMode,
        shutdownFinalized,
        pausedAt,
        emergencyAt,
        terminalRewardTime,
        maxPauseDuration,
        emergencyMaxDuration,
      },
      shutdownAt,
      claimCooldown,
      fees: { penaltyFeeBP, withdrawFeeBP, midTermFeeBP, feeTier1, feeTier2 },
      lockDuration,
      minEarlyExitAmountB,
      minClaimAmount,
      maxTransferFeeBP,
      tokenA: { address: poolA.stakingToken, symbol: symA, decimals: decA, balance: balA, allowance: allowA },
      tokenB: { address: poolB.stakingToken, symbol: symB, decimals: decB, balance: balB, allowance: allowB },
      coreBalanceB,
      user:
        address && u.data
          ? {
              a: toUser(u.data[0]),
              b: toUser(u.data[1]),
              unlockTimeB: u.data[2],
              stakeTimestampB: u.data[3],
              lastClaimTime: u.data[4],
            }
          : undefined,
    },
  };
}
