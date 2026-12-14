"use client";

import { Gift, Repeat2, Timer } from "lucide-react";
import { useAccount } from "wagmi";
import { core } from "@/config/contracts";
import type { Protocol } from "@/hooks/useProtocol";
import { useTx } from "@/hooks/useTx";
import { fmtAmount, fmtDuration } from "@/lib/format";
import { previewRewards, type ProtocolPhase } from "@/lib/protocol";
import { Badge, Button, Card, CardTitle, TokenIcon } from "./ui";

/**
 * 奖励面板：实时预估两个池子的奖励，提供领取 / 全部领取 / 复投。
 * 按钮可用性严格对照合约规则（状态、24h 冷却、最小领取额、坏账、容量上限），
 * 不满足时直接说明原因，而不是让用户点了再失败。
 */
export function RewardsPanel({
  p,
  phase,
  now,
  effTime,
}: {
  p: Protocol;
  phase: ProtocolPhase;
  now: bigint;
  effTime: bigint;
}) {
  const { isConnected } = useAccount();
  const { send, pending } = useTx();
  const c = core!;
  const sym = p.tokenB.symbol;
  const dec = p.tokenB.decimals;

  const rA = p.user ? previewRewards(p.poolA, p.user.a, effTime) : 0n;
  const rB = p.user ? previewRewards(p.poolB, p.user.b, effTime) : 0n;
  const total = rA + rB;

  const claimPhase = phase === "normal" || phase === "pauseExpired" || phase === "shutdown";
  const minExempt = phase === "pauseExpired" || phase === "shutdown";
  const badDebt = p.poolA.badDebt > 0n || p.poolB.badDebt > 0n;
  const cooldownEnds = p.user && p.user.lastClaimTime > 0n ? p.user.lastClaimTime + p.claimCooldown : 0n;
  const cooling = cooldownEnds > now;
  const min = p.minClaimAmount;

  function claimBlock(r: bigint): string | undefined {
    if (!isConnected) return "请先连接钱包";
    if (!claimPhase) return phase === "emergency" ? "紧急模式下暂停领奖" : "暂停中，暂不可领奖";
    if (cooling) return "冷却中";
    if (badDebt) return "存在坏账，请用全部领取";
    if (r === 0n) return "暂无奖励";
    if (!minExempt && r < min) return `不足最小领取额 ${fmtAmount(min, dec)}`;
    return undefined;
  }

  function claimAllBlock(): string | undefined {
    if (!isConnected) return "请先连接钱包";
    if (!claimPhase) return "当前状态不可领奖";
    if (cooling) return "冷却中";
    if (total === 0n) return "暂无奖励";
    const strict = !minExempt && !badDebt;
    if (strict && ((rA > 0n && rA < min) || (rB > 0n && rB < min)))
      return `每个池子的奖励都需达到 ${fmtAmount(min, dec)}，可改用复投`;
    return undefined;
  }

  function compoundBlock(): string | undefined {
    if (!isConnected) return "请先连接钱包";
    if (phase !== "normal") return "仅正常状态可复投";
    if (cooling) return "冷却中";
    if (badDebt) return "存在坏账，暂不可复投";
    if (total === 0n) return "暂无奖励";
    const cap = p.poolB.maxTVLCap;
    if (cap !== 0n && p.poolB.totalStaked + total > cap) return "Pool B 容量不足";
    return undefined;
  }

  const items = [
    { key: "A", label: "Pool A 奖励", value: rA, fn: "claimA" as const },
    { key: "B", label: "Pool B 奖励", value: rB, fn: "claimB" as const },
  ];

  return (
    <Card>
      <CardTitle
        right={
          cooling ? (
            <Badge tone="warn">
              <Timer className="size-3" /> {fmtDuration(Number(cooldownEnds - now))} 后可再次领取
            </Badge>
          ) : (
            <Badge tone="good">可领取</Badge>
          )
        }
      >
        我的奖励
      </CardTitle>

      <div className="rounded-2xl border border-line bg-gradient-to-br from-accent/15 via-panel-2 to-accent-2/10 p-4">
        <div className="text-xs text-muted">待领取总额（实时预估）</div>
        <div className="mt-1 flex items-center gap-2">
          <TokenIcon symbol={sym} size={28} />
          <span className="num text-3xl font-semibold tracking-tight">{fmtAmount(total, dec, 6)}</span>
          <span className="text-muted">{sym}</span>
        </div>
      </div>

      <div className="mt-3 space-y-2">
        {items.map((it) => {
          const block = claimBlock(it.value);
          return (
            <div key={it.key} className="flex items-center justify-between rounded-2xl border border-line bg-bg/40 px-4 py-3">
              <div>
                <div className="text-xs text-muted">{it.label}</div>
                <div className="num font-semibold">
                  {fmtAmount(it.value, dec, 6)} <span className="text-muted">{sym}</span>
                </div>
              </div>
              <Button
                variant="secondary"
                className="h-9"
                disabled={!!block}
                title={block}
                loading={pending === `领取 Pool ${it.key} 奖励`}
                onClick={() => send(`领取 Pool ${it.key} 奖励`, { ...c, functionName: it.fn })}
              >
                领取
              </Button>
            </div>
          );
        })}
      </div>

      <div className="mt-4 grid grid-cols-2 gap-2">
        <Button
          disabled={!!claimAllBlock()}
          title={claimAllBlock()}
          loading={pending === "全部领取"}
          onClick={() => send("全部领取", { ...c, functionName: "forceClaimAll" })}
        >
          <Gift className="size-4" /> 全部领取
        </Button>
        <Button
          variant="secondary"
          disabled={!!compoundBlock()}
          title={compoundBlock()}
          loading={pending === "复投"}
          onClick={() => send("复投", { ...c, functionName: "compoundB" })}
        >
          <Repeat2 className="size-4" /> 复投到 Pool B
        </Button>
      </div>

      <p className="mt-3 text-xs leading-relaxed text-muted">
        领取、全部领取与复投共用 24 小时冷却。复投会把两个池子的奖励转为 Pool B 本金，并顺延 Pool B 的锁仓时间。
        {!minExempt && ` 单个池子奖励需达到 ${fmtAmount(min, dec)} ${sym} 才能领取（复投不受限制）。`}
        {badDebt && " 协议当前存在坏账：全部领取按可用余额先到先得，未领部分保留。"}
      </p>
    </Card>
  );
}
