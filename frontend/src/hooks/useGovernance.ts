"use client";

import { useQuery } from "@tanstack/react-query";
import {
  type Address,
  decodeFunctionData,
  type Hash,
  type Hex,
  type PublicClient,
  zeroHash,
} from "viem";
import { useReadContracts } from "wagmi";
import { getBlockTimestamp, logsClient } from "@/lib/logsClient";
import { facadeAbi, timelockAbi } from "@/abi/governance";
import { core } from "@/config/contracts";
import { blockTimes, logQueryOptions, scanLogs, START_BLOCK } from "@/lib/logs";

/**
 * 治理数据：Facade、两个时间锁的地址和延迟，以及时间锁上的全部提案。
 * 提案来自时间锁事件：CallScheduled（排期）、CallSalt（非 0 salt）、CallExecuted（已执行）、Cancelled（已取消）。
 */

export type TimelockKind = "gov" | "super";
export type ProposalStatus = "pending" | "ready" | "executed" | "cancelled";

/** 批次中的一步（单笔提案只有一步）。 */
export type ProposalCall = {
  index: bigint;
  target: Address;
  value: bigint;
  data: Hex;
  call?: { functionName: string; args: readonly unknown[] };
};

export type Proposal = {
  id: Hash;
  timelock: Address;
  kind: TimelockKind;
  target: Address;
  value: bigint;
  data: Hex;
  predecessor: Hash;
  salt: Hash;
  delay: bigint;
  /** 排期所在区块时间 + delay = 最早可执行时间 */
  eta?: number;
  scheduledAt?: number;
  scheduledTx: Hash;
  executedTx?: Hash;
  status: ProposalStatus;
  /** Facade 上被调用的函数（解码失败时为 undefined，例如目标不是 Facade） */
  call?: { functionName: string; args: readonly unknown[] };
  calls: ProposalCall[];
};

export type GovernanceInfo = {
  facade: Address;
  timelocks: { kind: TimelockKind; address: Address; delay: bigint }[];
  feeRecipient: Address;
  maxTransferFeeBP: bigint;
  unpauseCooldown: bigint;
};

/** 治理结构：地址和延迟（链上读取，不依赖配置）。 */
export function useGovernanceInfo(): GovernanceInfo | undefined {
  const c = core!;
  const base = useReadContracts({
    allowFailure: false,
    contracts: [
      { ...c, functionName: "currentAdmin" },
      { ...c, functionName: "feeRecipient" },
      { ...c, functionName: "maxTransferFeeBP" },
      { ...c, functionName: "UNPAUSE_COOLDOWN" },
    ],
    query: { enabled: !!core, refetchInterval: 15_000 },
  });
  const facade = base.data?.[0];
  const tls = useReadContracts({
    allowFailure: false,
    contracts: [
      { address: facade, abi: facadeAbi, functionName: "timelockGovernance" },
      { address: facade, abi: facadeAbi, functionName: "timelockSuper" },
    ],
    query: { enabled: !!facade },
  });
  const [gov, sup] = tls.data ?? [];
  const delays = useReadContracts({
    allowFailure: false,
    contracts: [
      { address: gov, abi: timelockAbi, functionName: "getMinDelay" },
      { address: sup, abi: timelockAbi, functionName: "getMinDelay" },
    ],
    query: { enabled: !!gov && !!sup, refetchInterval: 15_000 },
  });

  if (!base.data || !gov || !sup || !delays.data) return undefined;
  return {
    facade: base.data[0],
    feeRecipient: base.data[1],
    maxTransferFeeBP: base.data[2],
    unpauseCooldown: base.data[3],
    timelocks: [
      { kind: "gov", address: gov, delay: delays.data[0] },
      { kind: "super", address: sup, delay: delays.data[1] },
    ],
  };
}

export type TimelockLog = {
  eventName: string;
  args: Record<string, never>;
  blockNumber: bigint | null;
  transactionHash: Hash | null;
};

export type ScheduledStatus = {
  id: Hash;
  status: ProposalStatus;
  executedTx?: Hash;
};

/**
 * 纯函数：从时间锁事件数组推导每条 CallScheduled 的状态。
 * 按返回顺序与 CallScheduled 事件一一对应。
 */
export function deriveStatuses(logs: TimelockLog[]): ScheduledStatus[] {
  const generation = new Map<string, number>();
  const cancelledGen = new Set<string>();
  const executedGen = new Set<string>();
  const executedTxMap = new Map<string, Hash>();

  for (const l of logs) {
    if (l.eventName === "CallScheduled") {
      const cur = generation.get(l.args.id) ?? 0;
      generation.set(l.args.id, l.args.index === 0n ? cur + 1 : Math.max(cur, 1));
    }
    if (l.eventName === "Cancelled") {
      cancelledGen.add(`${l.args.id}:${generation.get(l.args.id) ?? 0}`);
    }
    if (l.eventName === "CallExecuted") {
      const gen = generation.get(l.args.id) ?? 0;
      executedGen.add(`${l.args.id}:${gen}`);
      executedTxMap.set(`${l.args.id}:${gen}`, l.transactionHash!);
    }
  }

  const scheduledIdx = new Map<string, number>();
  const result: ScheduledStatus[] = [];
  for (const l of logs) {
    if (l.eventName !== "CallScheduled") continue;
    const cur = scheduledIdx.get(l.args.id) ?? 0;
    const idx = l.args.index === 0n ? cur + 1 : Math.max(cur, 1);
    scheduledIdx.set(l.args.id, idx);
    const gen = `${l.args.id}:${idx}`;
    result.push({
      id: l.args.id,
      status: executedGen.has(gen)
        ? "executed"
        : cancelledGen.has(gen)
          ? "cancelled"
          : "pending",
      executedTx: executedTxMap.get(gen),
    });
  }
  return result;
}

/**
 * 同一批次在链上会发出多条 CallScheduled（id 和排期交易都相同，index 不同）。
 * 合并成一个提案，步骤按 index 排序，执行时必须整批提交。
 */
function mergeBatches(list: Proposal[]): Proposal[] {
  const groups = new Map<string, Proposal>();
  for (const p of list) {
    const key = `${p.timelock}:${p.id}:${p.scheduledTx}`;
    const g = groups.get(key);
    if (g) g.calls.push(...p.calls);
    else groups.set(key, { ...p, calls: [...p.calls] });
  }
  for (const g of groups.values()) {
    g.calls.sort((x, y) => (x.index < y.index ? -1 : x.index > y.index ? 1 : 0));
    // 顶层字段与第一步保持一致，供旧代码使用
    Object.assign(g, { target: g.calls[0].target, value: g.calls[0].value, data: g.calls[0].data, call: g.calls[0].call });
  }
  return [...groups.values()];
}

async function fetchProposals(
  client: PublicClient,
  timelocks: GovernanceInfo["timelocks"],
): Promise<Proposal[]> {
  const latest = await client.getBlockNumber();
  const all: Proposal[] = [];
  const scheduledBlock = new Map<Proposal, bigint>();

  for (const tl of timelocks) {
    // 不传 eventName：一次取回该时间锁的所有事件，再按名字分组
    const logs = await scanLogs(
      async (fromBlock, toBlock) =>
        (await client.getContractEvents({
          address: tl.address,
          abi: timelockAbi,
          fromBlock,
          toBlock,
          strict: true,
        })) as unknown as TimelockLog[],
      latest,
      `timelock:${tl.address}`,
    );

    const statuses = deriveStatuses(logs);

    const salts = new Map<string, Hash>();
    for (const l of logs) {
      if (l.eventName === "CallSalt") salts.set(l.args.id, l.args.salt);
    }

    let si = 0;
    for (const l of logs) {
      if (l.eventName !== "CallScheduled") continue;
      const s = statuses[si++];
      const a = l.args;
      const data = a.data as Hex;
      let call: Proposal["call"];
      try {
        const d = decodeFunctionData({ abi: facadeAbi, data });
        call = { functionName: d.functionName, args: d.args ?? [] };
      } catch {
        call = undefined;
      }
      const p: Proposal = {
        id: a.id,
        timelock: tl.address,
        kind: tl.kind,
        target: a.target,
        value: a.value,
        data,
        predecessor: a.predecessor,
        salt: salts.get(a.id) ?? zeroHash,
        delay: a.delay,
        scheduledTx: l.transactionHash!,
        executedTx: s.executedTx,
        status: s.status,
        call,
        calls: [{ index: a.index, target: a.target, value: a.value, data, call }],
      };
      all.push(p);
      scheduledBlock.set(p, l.blockNumber!);
    }
  }

  const times = await blockTimes(
    getBlockTimestamp,
    [...scheduledBlock.values()],
    500,
  );
  for (const p of all) {
    const t = times.get(scheduledBlock.get(p)!);
    p.scheduledAt = t;
    p.eta = t === undefined ? undefined : t + Number(p.delay);
  }
  // 同批次合并为一个提案；新的在前
  const merged = mergeBatches(all);
  merged.sort((x, y) => (y.scheduledAt ?? 0) - (x.scheduledAt ?? 0));
  return merged;
}

/** 全部提案。状态里的 ready 由调用方用链上时间判断（倒计时需要每秒更新）。 */
export function useProposals(info?: GovernanceInfo) {
  const client = logsClient;
  return useQuery({
    queryKey: [
      "proposals",
      info?.timelocks.map((t) => t.address).join(","),
      START_BLOCK.toString(),
    ],
    queryFn: () => fetchProposals(client!, info!.timelocks),
    enabled: !!client && !!info,
    ...logQueryOptions,
    placeholderData: (prev) => prev,
  });
}

export function statusAt(p: Proposal, now: bigint): ProposalStatus {
  if (p.status !== "pending") return p.status;
  return p.eta !== undefined && BigInt(p.eta) <= now ? "ready" : "pending";
}
