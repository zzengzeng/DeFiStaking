"use client";

import { Lock, ShieldAlert } from "lucide-react";
import { useState } from "react";
import { erc20Abi } from "viem";
import { useAccount } from "wagmi";
import { core } from "@/config/contracts";
import type { Protocol } from "@/hooks/useProtocol";
import { useTx } from "@/hooks/useTx";
import { fmtAmount, fmtCompact, fmtDate, fmtDuration, fmtPercent, safeParse } from "@/lib/format";
import { previewWithdrawB, type ProtocolPhase, minReceived } from "@/lib/protocol";
import { AddTokenButton } from "./AddTokenButton";
import { AmountInput } from "./AmountInput";
import { Badge, Button, Card, Row, Tabs, TokenIcon } from "./ui";

type Mode = "stake" | "withdraw";

export function PoolCard({
  pool,
  p,
  phase,
  now,
}: {
  pool: "A" | "B";
  p: Protocol;
  phase: ProtocolPhase;
  now: bigint;
}) {
  const { isConnected } = useAccount();
  const { send, pending } = useTx();
  const [mode, setMode] = useState<Mode>("stake");
  const [input, setInput] = useState("");

  const info = pool === "A" ? p.poolA : p.poolB;
  const token = pool === "A" ? p.tokenA : p.tokenB;
  const reward = p.tokenB;
  const staked = (pool === "A" ? p.user?.a.staked : p.user?.b.staked) ?? 0n;
  const amount = safeParse(input, token.decimals);
  const c = core!;

  const canStake = phase === "normal";
  const canWithdraw = phase === "normal" || phase === "pauseExpired" || phase === "shutdown";
  const feeExempt = phase === "shutdown" || phase === "pauseExpired";

  // ---------- 容量 ----------
  const cap = info.maxTVLCap;
  const capLeft = cap === 0n ? undefined : cap > info.totalStaked ? cap - info.totalStaked : 0n;
  const capPct = cap === 0n ? 0 : Math.min(100, Number((info.totalStaked * 10_000n) / cap) / 100);

  // ---------- 输入校验：在点按钮之前就告诉用户哪里不对 ----------
  let problem: string | undefined;
  if (input && amount === undefined) problem = "请输入有效数字";
  else if (amount !== undefined && amount > 0n) {
    if (mode === "stake") {
      if (amount > token.balance) problem = "钱包余额不足";
      else if (amount < info.minStakeAmount) problem = `最少质押 ${fmtAmount(info.minStakeAmount, token.decimals)}`;
      else if (capLeft !== undefined && amount > capLeft)
        problem = `超出池子容量，最多还能存 ${fmtAmount(capLeft, token.decimals)}`;
    } else if (amount > staked) problem = "超过你的质押数量";
  }

  // ---------- Pool B 提取费用预估 ----------
  const preview =
    pool === "B" && mode === "withdraw" && amount && p.user
      ? previewWithdrawB(amount, p.fees, p.user.unlockTimeB, p.user.stakeTimestampB, now, feeExempt)
      : undefined;
  if (!problem && preview?.kind === "early" && amount! < p.minEarlyExitAmountB)
    problem = `提前退出最少 ${fmtAmount(p.minEarlyExitAmountB, token.decimals)}`;

  const needsApprove = mode === "stake" && amount !== undefined && amount > 0n && token.allowance < amount;
  const ready = isConnected && amount !== undefined && amount > 0n && !problem;

  async function onSubmit() {
    if (!amount) return;
    if (mode === "stake") {
      if (needsApprove) {
        await send(`授权 ${token.symbol}`, {
          address: token.address,
          abi: erc20Abi,
          functionName: "approve",
          args: [c.address, amount],
        });
        return;
      }
      const ok = await send(`质押 ${token.symbol}`, {
        ...c,
        functionName: pool === "A" ? "stakeA" : "stakeB",
        args: [amount],
      });
      if (ok) setInput("");
    } else {
      const ok = await send(`提取 ${token.symbol}`, {
        ...c,
        functionName: pool === "A" ? "withdrawA" : "withdrawB",
        args: [amount],
      },
      { describeNet: (net) => `实际到账 ${fmtAmount(net, token.decimals)} ${token.symbol}` }
      );
      if (ok) setInput("");
    }
  }

  const actionLabel = !isConnected
    ? "请先连接钱包"
    : mode === "stake"
      ? !canStake
        ? "当前状态不可质押"
        : needsApprove
          ? `授权 ${token.symbol}`
          : "质押"
      : !canWithdraw
        ? phase === "emergency"
          ? "请使用下方紧急提取"
          : "暂停中，暂不可提取"
        : "提取";

  const unlockLeft = p.user && p.user.unlockTimeB > now ? Number(p.user.unlockTimeB - now) : 0;

  return (
    <Card className="flex flex-col">
      <div className="mb-4">
        <div className="flex items-center gap-3">
          <TokenIcon symbol={token.symbol} size={42} />
          <div>
            <div className="flex items-center gap-2">
              <h2 className="text-lg font-semibold">Pool {pool}</h2>
              {pool === "B" && (
                <Badge tone="accent">
                  <Lock className="size-3" /> 锁仓 {fmtDuration(Number(p.lockDuration))}
                </Badge>
              )}
            </div>
            <p className="text-sm text-muted">
              质押 {token.symbol}，赚取 {reward.symbol}
            </p>
          </div>
          <AddTokenButton token={token} className="ml-auto self-start" label />
        </div>
        <div className="mt-4" />
        <Tabs<Mode>
          full
          value={mode}
          onChange={(m) => (setMode(m), setInput(""))}
          items={[
            { value: "stake", label: "质押" },
            { value: "withdraw", label: "提取" },
          ]}
        />
      </div>

      <AmountInput
        value={input}
        onChange={setInput}
        symbol={token.symbol}
        decimals={token.decimals}
        max={mode === "stake" ? token.balance : staked}
        maxLabel={mode === "stake" ? "钱包余额" : "可提取"}
        disabled={mode === "stake" ? !canStake : !canWithdraw}
      />

      {preview && (
        <div className="mt-3 rounded-2xl border border-line bg-bg/40 px-4 py-2">
          <Row
            label={
              preview.kind === "early"
                ? `提前退出罚金 (${fmtPercent(preview.bp)})`
                : preview.kind === "fee"
                  ? `提取手续费 (${fmtPercent(preview.bp)})`
                  : "手续费"
            }
            value={
              preview.kind === "exempt" ? (
                <span className="text-good">免收</span>
              ) : preview.fee === 0n ? (
                <span className="text-good">0</span>
              ) : (
                `${fmtAmount(preview.fee, token.decimals)} ${token.symbol}`
              )
            }
          />
          {p.maxTransferFeeBP === 0n ? (
            <Row label="到账" value={`${fmtAmount(preview.net, token.decimals)} ${token.symbol}`} />
          ) : (
            <>
              <Row label="合约转出" value={`${fmtAmount(preview.net, token.decimals)} ${token.symbol}`} />
              <Row
                label="钱包至少收到"
                value={`${fmtAmount(minReceived(preview.net, p.maxTransferFeeBP), token.decimals)} ${token.symbol}`}
              />
              <p className="pb-1 text-xs text-muted">
                {token.symbol} 转账时可能被代币合约另行扣税（上限 {fmtPercent(p.maxTransferFeeBP)}），实际到账以交易结果为准。
              </p>
            </>
          )}
          {preview.kind === "early" && (
            <p className="pb-1 text-xs text-warn">
              仍在锁仓期内（还剩 {fmtDuration(unlockLeft)}），罚金会进入奖励池。已赚取的奖励不受影响。
            </p>
          )}
        </div>
      )}

      {problem && <p className="mt-2 text-sm text-bad">{problem}</p>}

      <Button
        className="mt-4 w-full"
        disabled={!ready || (mode === "stake" ? !canStake : !canWithdraw)}
        loading={!!pending}
        onClick={onSubmit}
      >
        {actionLabel}
      </Button>

      {phase === "emergency" && staked > 0n && (
        <Button
          variant="danger"
          className="mt-2 w-full"
          loading={pending === `紧急提取 ${token.symbol}`}
          onClick={() =>
            send(`紧急提取 ${token.symbol}`, {
              ...c,
              functionName: pool === "A" ? "emergencyWithdrawA" : "emergencyWithdrawB",
            })
          }
        >
          <ShieldAlert className="size-4" /> 紧急提取全部本金（奖励保留）
        </Button>
      )}

      <div className="mt-5 border-t border-line pt-3">
        <Row label="你的质押" value={`${fmtAmount(staked, token.decimals)} ${token.symbol}`} />
        {pool === "B" && p.user && staked > 0n && (
          <Row
            label="解锁时间"
            value={
              unlockLeft > 0 ? (
                <span title={fmtDate(p.user.unlockTimeB)}>{fmtDuration(unlockLeft)} 后</span>
              ) : (
                <span className="text-good">已解锁</span>
              )
            }
          />
        )}
        <Row label="池子总质押" value={`${fmtCompact(info.totalStaked, token.decimals)} ${token.symbol}`} />
        <Row
          label="池子容量"
          value={cap === 0n ? "不限" : `${capPct.toFixed(1)}% · 上限 ${fmtCompact(cap, token.decimals)}`}
        />
        {cap !== 0n && (
          <div className="my-1.5 h-1.5 overflow-hidden rounded-full bg-panel-2">
            <div
              className="h-full rounded-full bg-gradient-to-r from-accent to-accent-2"
              style={{ width: `${capPct}%` }}
            />
          </div>
        )}
        {info.minStakeAmount > 0n && (
          <Row label="最小质押" value={`${fmtAmount(info.minStakeAmount, token.decimals)} ${token.symbol}`} />
        )}
      </div>
    </Card>
  );
}

