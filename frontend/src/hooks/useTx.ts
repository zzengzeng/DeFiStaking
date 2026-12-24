"use client";

import { useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";
import type { Abi, ContractFunctionArgs, ContractFunctionName } from "viem";
import { useAccount, useConfig } from "wagmi";
import { simulateContract, waitForTransactionReceipt, writeContract } from "wagmi/actions";
import { errorMessage } from "@/lib/errors";
import { parseEventLogs } from "viem";
import { dualPoolAbi } from "@/abi/dualPool";

type Call<TAbi extends Abi, TName extends ContractFunctionName<TAbi, "nonpayable" | "payable">> = {
  address: `0x${string}`;
  abi: TAbi;
  functionName: TName;
  args?: ContractFunctionArgs<TAbi, "nonpayable" | "payable", TName>;
};

/**
 * 发送交易的统一流程（主流 dApp 的做法）：
 * 1. 先 simulate：合约会 revert 时直接在钱包弹窗前给出可读原因，不浪费 gas；
 * 2. 钱包签名发送；
 * 3. 等待上链，toast 提示结果，并刷新所有链上数据。
 */
export function useTx() {
  const config = useConfig();
  const { address } = useAccount();
  const queryClient = useQueryClient();
  const [pending, setPending] = useState<string | null>(null);

  async function send<TAbi extends Abi, TName extends ContractFunctionName<TAbi, "nonpayable" | "payable">>(
    label: string,
    call: Call<TAbi, TName>,
    opts?: { describeNet?: (net: bigint) => string },
  ): Promise<boolean> {
    if (!address) {
      toast.error("请先连接钱包");
      return false;
    }
    setPending(label);
    const id = toast.loading(`${label}：等待钱包确认…`);
    try {
      // 泛型在 wagmi action 之间传递较复杂，这里放宽类型，调用方已由 Call 约束
      const { request } = await simulateContract(config, { ...call, account: address } as never);
      const hash = await writeContract(config, request);
      toast.loading(`${label}：交易已发送，等待上链…`, { id });
      const receipt = await waitForTransactionReceipt(config, { hash });
      if (receipt.status !== "success") throw new Error("交易执行失败");
      const net = opts?.describeNet ? netReceivedFromLogs(receipt.logs, address) : 0n;
      toast.success(`${label}成功`, {
        id,
        description: net > 0n ? opts!.describeNet!(net) : undefined,
      });
      await queryClient.invalidateQueries();
      return true;
    } catch (err) {
      toast.error(`${label}失败`, { id, description: errorMessage(err) });
      return false;
    } finally {
      setPending(null);
    }
  }

  return { send, pending };
}

/** 从回执里汇总 Core 转给 user 的实际到账（OutboundTransfer.netReceived）。 */
export function netReceivedFromLogs(logs: readonly { address: string; data: `0x${string}`; topics: readonly `0x${string}`[] }[], user: string) {
  const events = parseEventLogs({ abi: dualPoolAbi, eventName: "OutboundTransfer", logs: logs as never });
  let net = 0n;
  for (const e of events) if (e.args.to.toLowerCase() === user.toLowerCase()) net += e.args.netReceived;
  return net;
}
