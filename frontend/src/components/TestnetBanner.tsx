"use client";

import { FlaskConical } from "lucide-react";
import { targetChain } from "@/config/wagmi";

/**
 * 测试网 / 本地链提示条：说明这是演示环境、代币没有真实价值。
 * 目前前端只支持本地链和 Sepolia；以后接入主网时要在这里排除主网。
 */
export function TestnetBanner() {
  const local = targetChain.id === 31337;
  return (
    <div className="border-b border-warn/20 bg-warn/10">
      <div className="mx-auto flex max-w-7xl items-center justify-center gap-2 px-4 py-2 text-center text-xs text-warn">
        <FlaskConical className="size-3.5 shrink-0" />
        <span>
          {local ? "本地链演示" : `${targetChain.name} 测试网演示`} · 测试币无真实价值，可在页面上免费领取 ·
          合约未经审计，请勿用于真实资产
        </span>
      </div>
    </div>
  );
}
