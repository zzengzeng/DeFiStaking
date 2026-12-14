"use client";

import { WalletMinimal } from "lucide-react";
import { toast } from "sonner";
import { useAccount, useWatchAsset } from "wagmi";
import type { TokenMeta } from "@/hooks/useProtocol";
import { cn } from "./ui";

/**
 * "添加到钱包"：调用 EIP-747 wallet_watchAsset，让 MetaMask 等钱包显示这个代币的余额。
 * 不是交易，不花 gas；钱包会弹窗让用户确认。
 */
export function AddTokenButton({ token, className, label }: { token: TokenMeta; className?: string; label?: boolean }) {
  const { isConnected } = useAccount();
  const { watchAssetAsync } = useWatchAsset();
  if (!isConnected) return null;

  async function add() {
    try {
      const ok = await watchAssetAsync({
        type: "ERC20",
        options: { address: token.address, symbol: token.symbol.slice(0, 11), decimals: token.decimals },
      });
      if (ok) toast.success(`${token.symbol} 已添加到钱包`);
    } catch {
      toast.error("当前钱包不支持添加代币，请在钱包中手动导入合约地址");
    }
  }

  return (
    <button
      type="button"
      onClick={add}
      title={`把 ${token.symbol} 添加到钱包`}
      className={cn(
        "inline-flex items-center gap-1 rounded-lg border border-line px-2 py-1 text-xs text-muted transition hover:border-accent/50 hover:text-text",
        className,
      )}
    >
      <WalletMinimal className="size-3.5" />
      {label ? `添加 ${token.symbol}` : "+"}
    </button>
  );
}
