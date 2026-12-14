"use client";

import { ExternalLink, RefreshCw } from "lucide-react";
import { coreAddress, core, POOL } from "@/config/contracts";
import { targetChain } from "@/config/wagmi";
import type { Protocol } from "@/hooks/useProtocol";
import { useTx } from "@/hooks/useTx";
import { fmtAmount, fmtDate, fmtDuration, fmtPercent, shortAddr } from "@/lib/format";
import { Button, Card, CardTitle, Row } from "./ui";

/** 协议参数与透明度信息。真实项目通常会公开这些参数，方便用户核对。 */
export function ProtocolInfo({ p, effTime }: { p: Protocol; effTime: bigint }) {
  const { send, pending } = useTx();
  const b = p.tokenB;
  const explorer = targetChain.blockExplorers?.default.url;

  const window = (finish: bigint) =>
    finish > effTime ? `${fmtDuration(Number(finish - effTime))} 后结束` : finish > 0n ? `已结束 (${fmtDate(finish)})` : "未开始";

  return (
    <Card>
      <CardTitle>协议信息</CardTitle>
      <div className="grid gap-x-8 sm:grid-cols-2">
        <div>
          <Row label="Pool A 奖励窗口" value={window(p.poolA.periodFinish)} />
          <Row label="Pool B 奖励窗口" value={window(p.poolB.periodFinish)} />
          <Row label="Pool A 剩余预算" value={`${fmtAmount(p.poolA.availableRewards, b.decimals, 2)} ${b.symbol}`} />
          <Row label="Pool B 剩余预算" value={`${fmtAmount(p.poolB.availableRewards, b.decimals, 2)} ${b.symbol}`} />
          <Row label="最小领取额" value={`${fmtAmount(p.minClaimAmount, b.decimals)} ${b.symbol}`} />
        </div>
        <div>
          <Row label="Pool B 锁仓期" value={fmtDuration(Number(p.lockDuration))} />
          <Row label="提前退出罚金" value={fmtPercent(p.fees.penaltyFeeBP)} hint="锁仓期内提取 Pool B，罚金进入奖励池" />
          <Row
            label={`提取手续费 (<${Number(p.fees.feeTier1) / 86400}天)`}
            value={fmtPercent(p.fees.withdrawFeeBP)}
          />
          <Row
            label={`提取手续费 (<${Number(p.fees.feeTier2) / 86400}天)`}
            value={fmtPercent(p.fees.midTermFeeBP)}
          />
          <Row label={`提取手续费 (≥${Number(p.fees.feeTier2) / 86400}天)`} value="0%" />
        </div>
      </div>

      <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-line pt-4 text-sm">
        <span className="text-muted">
          合约{" "}
          {explorer ? (
            <a
              className="inline-flex items-center gap-1 text-text hover:text-accent-2"
              href={`${explorer}/address/${coreAddress}`}
              target="_blank"
              rel="noreferrer"
            >
              {shortAddr(coreAddress)} <ExternalLink className="size-3" />
            </a>
          ) : (
            <span className="num text-text">{shortAddr(coreAddress)}</span>
          )}
        </span>
        <div className="flex gap-2">
          {(["A", "B"] as const).map((k) => (
            <Button
              key={k}
              variant="ghost"
              className="h-8 px-2 text-xs"
              title="长时间无人操作时，奖励结算可能积压，任何人都可以调用推进"
              loading={pending === `推进 Pool ${k} 结算`}
              onClick={() =>
                send(`推进 Pool ${k} 结算`, { ...core!, functionName: "crankCatchUpPool", args: [POOL[k]] })
              }
            >
              <RefreshCw className="size-3" /> 推进 Pool {k} 结算
            </Button>
          ))}
        </div>
      </div>
    </Card>
  );
}
