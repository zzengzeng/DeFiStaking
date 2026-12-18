"use client";

import { zeroAddress } from "viem";
import { useAccount, useReadContracts } from "wagmi";
import { core } from "@/config/contracts";

/**
 * 当前钱包是否持有 OPERATOR_ROLE，以及暂停相关的冷却信息。
 * 运维权限由合约判定；这里只决定是否显示运维入口，真正的权限检查在链上。
 */
export function useOperator() {
  const { address } = useAccount();
  const c = core!;

  const role = useReadContracts({
    allowFailure: false,
    contracts: [
      { ...c, functionName: "OPERATOR_ROLE" },
      { ...c, functionName: "lastUnpauseTime" },
      { ...c, functionName: "REPAUSE_COOLDOWN" },
    ],
    query: { enabled: !!core, staleTime: 30_000 },
  });

  const has = useReadContracts({
    allowFailure: false,
    contracts: [
      {
        ...c,
        functionName: "hasRole",
        args: [role.data?.[0] ?? "0x0000000000000000000000000000000000000000000000000000000000000000", address ?? zeroAddress],
      },
    ],
    query: { enabled: !!core && !!address && !!role.data, refetchInterval: 15_000 },
  });

  return {
    address,
    isOperator: !!address && has.data?.[0] === true,
    isLoading: role.isLoading || (!!address && has.isLoading),
    lastUnpauseTime: role.data?.[1],
    repauseCooldown: role.data?.[2],
  };
}
