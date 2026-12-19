"use client";

import type { Protocol } from "@/hooks/useProtocol";
import { fmtCompact, fmtDuration } from "@/lib/format";
import { SECONDS_PER_YEAR, isEmitting } from "@/lib/protocol";
import { Card } from "./ui";

/** 年化超过这个值时只显示 "> 1,000%"：总质押很小时数字会失真，且极高年化容易被误认为诈骗。 */
const APR_DISPLAY_CAP = 1_000;

function Stat({ label, value, sub }: { label: string; value: string; sub?: string }) {
  return (
    <Card className="p-4">
      <div className="text-xs text-muted">{label}</div>
      <div className="num mt-1.5 text-2xl font-semibold tracking-tight">{value}</div>
      {sub && <div className="mt-1 text-xs text-muted">{sub}</div>}
    </Card>
  );
}

/**
 * 顶部关键指标。Pool B 质押与奖励是同一种代币，APR 可直接算：rewardRate × 一年 ÷ 总质押；
 * Pool A 质押 TokenA、奖励 TokenB，两种代币不同，没有价格就算不出 APR，所以展示每日排放量。
 */
export function StatsGrid({ p, effTime }: { p: Protocol; effTime: bigint }) {
  const a = p.tokenA;
  const b = p.tokenB;
  const emitA = isEmitting(p.poolA, effTime);
  const emitB = isEmitting(p.poolB, effTime);

  const aprB =
    emitB && p.poolB.totalStaked > 0n
      ? Number((p.poolB.rewardRate * SECONDS_PER_YEAR * 10_000n) / p.poolB.totalStaked) / 100
      : undefined;

  const ends = [p.poolA, p.poolB].filter((pool) => isEmitting(pool, effTime)).map((pool) => pool.periodFinish);
  const nextEnd = ends.length ? ends.reduce((x, y) => (x < y ? x : y)) : undefined;

  return (
    <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
      <Stat label={`Pool A 总质押`} value={`${fmtCompact(p.poolA.totalStaked, a.decimals)} ${a.symbol}`} />
      <Stat label={`Pool B 总质押`} value={`${fmtCompact(p.poolB.totalStaked, b.decimals)} ${b.symbol}`} />
      <Stat
        label="Pool B 年化 (APR)"
        value={
          aprB === undefined
            ? "—"
            : aprB > APR_DISPLAY_CAP
              ? `> ${APR_DISPLAY_CAP.toLocaleString("en-US")}%`
              : `${aprB.toLocaleString("en-US", { maximumFractionDigits: 2 })}%`
        }
        sub={
          !emitB
            ? "当前没有进行中的奖励"
            : aprB !== undefined && aprB > APR_DISPLAY_CAP
              ? "质押量较少，年化会随质押增加快速下降"
              : "按当前发放速度估算"
        }
      />
      <Stat
        label="Pool A 每日奖励"
        value={emitA ? `${fmtCompact(p.poolA.rewardRate * 86_400n, b.decimals)} ${b.symbol}` : "—"}
        sub={nextEnd ? `最近一期还剩 ${fmtDuration(Number(nextEnd - effTime))}` : "当前没有进行中的奖励"}
      />
    </div>
  );
}
