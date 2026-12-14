"use client";

import { AlertTriangle } from "lucide-react";
import { useAccount, useChainId } from "wagmi";
import { coreAddress } from "@/config/contracts";
import { targetChain } from "@/config/wagmi";
import { useChainTime } from "@/hooks/useChainTime";
import { useProtocol } from "@/hooks/useProtocol";
import { effectiveTime, phaseOf } from "@/lib/protocol";
import { Faucet } from "./Faucet";
import { PoolCard } from "./PoolCard";
import { ProtocolInfo } from "./ProtocolInfo";
import { RewardsPanel } from "./RewardsPanel";
import { StatsGrid } from "./StatsGrid";
import { StatusBanner } from "./StatusBanner";
import { Card, Skeleton } from "./ui";

function Notice({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <Card className="flex gap-3 border-warn/30">
      <AlertTriangle className="mt-0.5 size-5 shrink-0 text-warn" />
      <div>
        <div className="font-semibold">{title}</div>
        <div className="mt-1 text-sm text-muted">{children}</div>
      </div>
    </Card>
  );
}

export function Dashboard() {
  const { isConnected } = useAccount();
  const chainId = useChainId();
  const now = useChainTime();
  const { data: p, error } = useProtocol();

  if (!coreAddress) {
    return (
      <Notice title="未配置合约地址">
        请在 <code>frontend/.env.local</code> 中设置 <code>NEXT_PUBLIC_CORE_ADDRESS</code>。本地开发可运行{" "}
        <code>script/local-demo.sh</code> 自动部署并写入。
      </Notice>
    );
  }

  if (error) {
    return (
      <Notice title="读取合约失败">
        请确认 {targetChain.name} 节点正在运行，且 Core 地址正确。
        <div className="mt-2 break-all font-mono text-xs opacity-70">{error.message.split("\n")[0]}</div>
      </Notice>
    );
  }

  if (!p) {
    return (
      <div className="space-y-4">
        <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          {[0, 1, 2, 3].map((i) => (
            <Skeleton key={i} className="h-24" />
          ))}
        </div>
        <div className="grid gap-4 lg:grid-cols-2 xl:grid-cols-[1fr_1fr_400px]">
          <Skeleton className="h-96" />
          <Skeleton className="h-96" />
          <Skeleton className="h-96" />
        </div>
      </div>
    );
  }

  const phase = phaseOf(p.state, now);
  const effTime = effectiveTime(p.state, now);

  return (
    <div className="space-y-4">
      {isConnected && chainId !== targetChain.id && (
        <Notice title="网络不匹配">请在钱包中切换到 {targetChain.name}。</Notice>
      )}
      <StatusBanner phase={phase} state={p.state} now={now} shutdownAt={p.shutdownAt} />
      <StatsGrid p={p} effTime={effTime} />
      <Faucet p={p} />
      <div className="grid items-start gap-4 lg:grid-cols-2 xl:grid-cols-[1fr_1fr_400px]">
        <PoolCard pool="A" p={p} phase={phase} now={now} />
        <PoolCard pool="B" p={p} phase={phase} now={now} />
        <div className="lg:col-span-2 xl:col-span-1">
          <RewardsPanel p={p} phase={phase} now={now} effTime={effTime} />
        </div>
      </div>
      <ProtocolInfo p={p} effTime={effTime} />
    </div>
  );
}
