"use client";

import { AlertOctagon, PauseCircle, Power, ShieldAlert, Unlock } from "lucide-react";
import { core } from "@/config/contracts";
import { useTx } from "@/hooks/useTx";
import { fmtDate, fmtDuration } from "@/lib/format";
import type { ProtocolPhase, ProtocolState } from "@/lib/protocol";
import { Button, cn } from "./ui";

/**
 * 协议状态横幅。对应 PRD §7：暂停（72h 后自动放开退出）、紧急（7 天后任何人可推进停机）、停机。
 * 正常状态不显示。
 */
export function StatusBanner({
  phase,
  state,
  now,
  shutdownAt,
}: {
  phase: ProtocolPhase;
  state: ProtocolState;
  now: bigint;
  shutdownAt: bigint;
}) {
  const { send, pending } = useTx();
  if (phase === "normal") return null;

  const pauseEnds = state.pausedAt + state.maxPauseDuration;
  const timeoutAt = state.emergencyAt + state.emergencyMaxDuration;

  const config = {
    paused: {
      tone: "warn",
      icon: PauseCircle,
      title: "协议已暂停",
      body: `存取、领奖与复投暂时关闭，奖励停止累积。若 ${fmtDuration(Number(pauseEnds - now))} 后仍未恢复，将自动开放提取本金（免手续费）和领奖。`,
    },
    pauseExpired: {
      tone: "warn",
      icon: Unlock,
      title: "暂停已超过 72 小时：退出通道已开放",
      body: "可以提取本金（Pool B 免罚金与手续费）并领取奖励（不受最小领取额限制）。质押与复投仍关闭。",
    },
    emergency: {
      tone: "bad",
      icon: ShieldAlert,
      title: "紧急模式",
      body:
        now >= timeoutAt
          ? "紧急模式已满 7 天，任何人都可以推进协议进入停机，之后即可领取奖励。"
          : `请使用“紧急提取”取回本金，奖励会保留。${fmtDuration(Number(timeoutAt - now))} 后任何人可推进停机并开放领奖。`,
    },
    shutdown: {
      tone: "bad",
      icon: Power,
      title: state.shutdownFinalized ? "协议已停机并完成清算" : "协议已停机",
      body: `停机时间 ${fmtDate(shutdownAt)}。所有锁仓视为解锁：提取本金免罚金、免手续费，奖励可随时领取。`,
    },
  }[phase];

  const Icon = config.icon ?? AlertOctagon;

  return (
    <div
      className={cn(
        "flex flex-col gap-3 rounded-3xl border p-4 sm:flex-row sm:items-center sm:justify-between",
        config.tone === "warn" ? "border-warn/30 bg-warn/10" : "border-bad/30 bg-bad/10",
      )}
    >
      <div className="flex gap-3">
        <Icon className={cn("mt-0.5 size-5 shrink-0", config.tone === "warn" ? "text-warn" : "text-bad")} />
        <div>
          <div className="font-semibold">{config.title}</div>
          <p className="mt-0.5 text-sm text-muted">{config.body}</p>
        </div>
      </div>
      {phase === "emergency" && now >= timeoutAt && core && (
        <Button
          variant="danger"
          loading={pending === "推进停机"}
          onClick={() => send("推进停机", { ...core!, functionName: "timeoutShutdown" })}
        >
          推进停机
        </Button>
      )}
    </div>
  );
}
