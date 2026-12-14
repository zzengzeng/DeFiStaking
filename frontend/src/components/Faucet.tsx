"use client";

import { Droplets } from "lucide-react";
import { parseUnits } from "viem";
import { useAccount } from "wagmi";
import { faucetEnabled, mockMintAbi } from "@/config/contracts";
import type { Protocol } from "@/hooks/useProtocol";
import { useTx } from "@/hooks/useTx";
import { Button, Card } from "./ui";

/** 仅本地 / 测试网：测试代币是 MockERC20，mint 对所有人开放。主网不会显示。 */
export function Faucet({ p }: { p: Protocol }) {
  const { address } = useAccount();
  const { send, pending } = useTx();
  if (!faucetEnabled || !address) return null;

  const tokens = [p.tokenA, p.tokenB];
  return (
    <Card className="flex flex-col items-start justify-between gap-3 p-4 sm:flex-row sm:items-center">
      <div className="flex items-center gap-2 text-sm">
        <Droplets className="size-4 text-accent-2" />
        <span className="text-muted">测试网水龙头：领取测试代币用于体验</span>
      </div>
      <div className="flex gap-2">
        {tokens.map((t) => (
          <Button
            key={t.address}
            variant="secondary"
            className="h-9"
            loading={pending === `领取 ${t.symbol}`}
            onClick={() =>
              send(`领取 ${t.symbol}`, {
                address: t.address,
                abi: mockMintAbi,
                functionName: "mint",
                args: [address, parseUnits("1000", t.decimals)],
              })
            }
          >
            领取 1,000 {t.symbol}
          </Button>
        ))}
      </div>
    </Card>
  );
}
