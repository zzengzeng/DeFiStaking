"use client";

import { useQuery } from "@tanstack/react-query";
import type { Address, Hash, PublicClient } from "viem";
import { useAccount } from "wagmi";
import { getBlockTimestamp, logsClient } from "@/lib/logsClient";
import { dualPoolAbi } from "@/abi/dualPool";
import { coreAddress } from "@/config/contracts";
import { blockTimes, logQueryOptions, scanLogs, START_BLOCK } from "@/lib/logs";
import {netReceivedFromLogs} from "./useTx";

/**
 * 用户的链上操作记录：直接读取合约事件（eth_getLogs），不依赖后端或 The Graph。
 * 从部署区块（deployments/<chainId>.json 的 startBlock）查到最新区块，分段逻辑见 lib/logs.ts。
 */

/** 回执不会变，读过就缓存。 */
const netCache = new Map<Hash, bigint>();

async function netByTx(client: PublicClient, user: Address, hashes: Hash[]) {
  const out = new Map<Hash, bigint>();
  for (const h of [...new Set(hashes)]) {
    const known = netCache.get(h);
    if (known !== undefined) { out.set(h, known); continue; }
    try {
      const r = await client.getTransactionReceipt({ hash: h });
      const net = netReceivedFromLogs(r.logs, user);
      netCache.set(h, net);
      out.set(h, net);
    } catch {
      // 读失败就不改，界面回退显示转出额
    }
  }
  return out;
}

export type HistoryKind =
  "stake" | "withdraw" | "claim" | "claimAll" | "compound" | "emergency";

export type HistoryItem = {
  id: string;
  kind: HistoryKind;
  pool?: "A" | "B";
  /** 主金额（质押量、提取到手量、领取总额、复投总额） */
  amount: bigint;
  /** 附加金额：提取手续费 / 罚金；紧急提取时为保留的奖励 */
  extra?: bigint;
  isEarly?: boolean;
  /** 金额单位：true = 质押代币（A 池为 TokenA），false = 奖励代币 TokenB */
  inStakeToken: boolean;
  blockNumber: bigint;
  timestamp?: number;
  txHash: Hash;
  gross?: bigint; // 合约转出额，有转账税时大于 amount
};

type EventName =
  | "Staked"
  | "Withdrawn"
  | "Claimed"
  | "ForceClaimedAll"
  | "Compounded"
  | "EmergencyWithdrawn";
const userArg: Record<EventName, "sender" | "user"> = {
  Staked: "sender",
  Withdrawn: "user",
  Claimed: "user",
  ForceClaimedAll: "sender",
  Compounded: "sender",
  EmergencyWithdrawn: "sender",
};

/** 已解码的事件日志（这里只用到这几个字段）。 */
type DecodedLog = {
  eventName: EventName;
  args: Record<string, never>;
  blockNumber: bigint | null;
  transactionHash: Hash | null;
  logIndex: number | null;
};

async function getEvents(
  client: PublicClient,
  user: Address,
  eventName: EventName,
  latest: bigint,
) {
  return scanLogs(
    async (fromBlock, toBlock) =>
      (await client.getContractEvents({
        address: coreAddress!,
        abi: dualPoolAbi,
        eventName,
        args: { [userArg[eventName]]: user } as never,
        fromBlock,
        toBlock,
        strict: true,
      })) as unknown as DecodedLog[],
    latest,
    `history:${coreAddress}:${user}:${eventName}`,
  );
}

const poolName = (p: number) => (p === 0 ? "A" : "B") as "A" | "B";
/** 只有一边有支付时标出具体池子，两边都有则不标（显示为 A + B）。 */
const paidPool = (a: bigint, b: bigint) =>
  a > 0n && b === 0n ? "A" : b > 0n && a === 0n ? "B" : undefined;

async function fetchHistory(
  client: PublicClient,
  user: Address,
): Promise<HistoryItem[]> {
  const latest = await client.getBlockNumber();
  const names = Object.keys(userArg) as EventName[];
  // 逐个事件查询：并发请求容易触发免费节点的每秒限流
  const results = [];
  for (const n of names) results.push(await getEvents(client, user, n, latest));

  const items: HistoryItem[] = [];
  for (const log of results.flat()) {
    const base = {
      id: `${log.transactionHash}-${log.logIndex}`,
      blockNumber: log.blockNumber!,
      txHash: log.transactionHash!,
    };
    // strict: true 保证 args 已完整解码
    const a = log.args;
    switch (log.eventName) {
      case "Staked":
        items.push({
          ...base,
          kind: "stake",
          pool: poolName(a.pool),
          amount: a.received,
          inStakeToken: true,
        });
        break;
      case "Withdrawn": {
        const amount = a.amount as bigint;
        const fee = a.feeOrPenalty as bigint;
        items.push({
          ...base,
          kind: "withdraw",
          pool: poolName(a.pool),
          amount: amount - fee,
          extra: fee,
          isEarly: a.isEarly,
          inStakeToken: true,
        });
        break;
      }
      case "Claimed":
        items.push({
          ...base,
          kind: "claim",
          pool: paidPool(a.paidA, a.paidB),
          amount: (a.paidA as bigint) + (a.paidB as bigint),
          inStakeToken: false,
        });
        break;
      case "ForceClaimedAll":
        items.push({
          ...base,
          kind: "claimAll",
          pool: paidPool(a.payA, a.payB),
          amount: (a.payA as bigint) + (a.payB as bigint),
          inStakeToken: false,
        });
        break;
      case "Compounded":
        items.push({
          ...base,
          kind: "compound",
          pool: "B",
          amount: (a.rewardA as bigint) + (a.rewardB as bigint),
          inStakeToken: false,
        });
        break;
      case "EmergencyWithdrawn":
        items.push({
          ...base,
          kind: "emergency",
          pool: poolName(a.pool),
          amount: a.principal,
          extra: a.rewardsRetained,
          inStakeToken: true,
        });
        break;
    }
  }

  items.sort((x, y) =>
    x.blockNumber === y.blockNumber
      ? x.id < y.id
        ? 1
        : -1
      : x.blockNumber < y.blockNumber
        ? 1
        : -1,
  );

  // 事件里不一定带时间，按区块补齐（只补最近 100 条，避免请求过多）
  const times = await blockTimes(
    getBlockTimestamp,
    items.slice(0, 100).map((i) => i.blockNumber),
  );
    const transferKinds = new Set<HistoryKind>(["withdraw", "claim", "claimAll", "emergency"]);
  const recent = items.slice(0, 100).filter((i) => transferKinds.has(i.kind));
  const nets = await netByTx(client, user, recent.map((i) => i.txHash));

  return items.map((i) => {
    const net = nets.get(i.txHash);
    return {
      ...i,
      timestamp: times.get(i.blockNumber),
      ...(net !== undefined && net > 0n ? { gross: i.amount, amount: net } : {}),
    };
  });
}


export function useHistory() {
  const { address } = useAccount();
  const client = logsClient;
  return useQuery({
    queryKey: ["history", coreAddress, address, START_BLOCK.toString()],
    queryFn: () => fetchHistory(client!, address!),
    enabled: !!client && !!address && !!coreAddress,
    ...logQueryOptions,
    placeholderData: (prev) => prev,
  });
}

