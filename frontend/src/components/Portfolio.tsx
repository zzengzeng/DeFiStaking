"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import { ArrowDownLeft, ArrowUpRight, ExternalLink, Gift, History, Lock, Repeat2, ShieldAlert } from "lucide-react";
import Link from "next/link";
import { useAccount } from "wagmi";
import { coreAddress } from "@/config/contracts";
import { targetChain } from "@/config/wagmi";
import { useChainTime } from "@/hooks/useChainTime";
import { type HistoryItem, type HistoryKind, useHistory } from "@/hooks/useHistory";
import { type Protocol, useProtocol } from "@/hooks/useProtocol";
import { fmtAmount, fmtDate, fmtDuration, shortAddr } from "@/lib/format";
import { effectiveTime, previewRewards } from "@/lib/protocol";
import { AddTokenButton } from "./AddTokenButton";
import { Badge, Card, CardTitle, Skeleton, TokenIcon } from "./ui";

const KIND: Record<HistoryKind, { label: string; icon: typeof Gift; tone: "good" | "warn" | "bad" | "accent" | "neutral" }> = {
  stake: { label: "质押", icon: ArrowDownLeft, tone: "accent" },
  withdraw: { label: "提取", icon: ArrowUpRight, tone: "neutral" },
  claim: { label: "领取奖励", icon: Gift, tone: "good" },
  claimAll: { label: "全部领取", icon: Gift, tone: "good" },
  compound: { label: "复投", icon: Repeat2, tone: "accent" },
  emergency: { label: "紧急提取", icon: ShieldAlert, tone: "bad" },
};

export function Portfolio() {
  const { isConnected } = useAccount();
  const { data: p } = useProtocol();
  const now = useChainTime();

  if (!coreAddress) return <Card>未找到当前链的部署清单，请先部署合约（本地运行 bash script/local-demo.sh）后重启 npm run dev。</Card>;

  if (!isConnected) {
    return (
      <Card className="flex flex-col items-center gap-4 py-14 text-center">
        <div className="grid size-14 place-items-center rounded-2xl bg-accent/15">
          <History className="size-7 text-accent" />
        </div>
        <div>
          <div className="text-lg font-semibold">连接钱包查看你的仓位</div>
          <p className="mt-1 text-sm text-muted">质押、奖励和历史记录都直接从链上读取</p>
        </div>
        <ConnectButton />
      </Card>
    );
  }

  if (!p?.user) {
    return (
      <div className="space-y-4">
        <div className="grid gap-3 sm:grid-cols-3">
          {[0, 1, 2].map((i) => (
            <Skeleton key={i} className="h-32" />
          ))}
        </div>
        <Skeleton className="h-80" />
      </div>
    );
  }

  return (
    <div className="space-y-4">
      <Summary p={p} now={now} />
      <HistoryTable p={p} />
    </div>
  );
}

function Summary({ p, now }: { p: Protocol; now: bigint }) {
  const u = p.user!;
  const eff = effectiveTime(p.state, now);
  const rA = previewRewards(p.poolA, u.a, eff);
  const rB = previewRewards(p.poolB, u.b, eff);
  const unlockLeft = u.unlockTimeB > now ? Number(u.unlockTimeB - now) : 0;

  const positions = [
    {
      pool: "A",
      token: p.tokenA,
      staked: u.a.staked,
      reward: rA,
      note: "随时可提取，无手续费",
    },
    {
      pool: "B",
      token: p.tokenB,
      staked: u.b.staked,
      reward: rB,
      note:
        u.b.staked === 0n ? "锁仓期 " + fmtDuration(Number(p.lockDuration)) : unlockLeft > 0 ? `${fmtDuration(unlockLeft)} 后解锁` : "已解锁",
      locked: unlockLeft > 0 && u.b.staked > 0n,
    },
  ] as const;

  return (
    <div className="grid gap-3 lg:grid-cols-3">
      {positions.map((x) => (
        <Card key={x.pool}>
          <div className="flex items-start justify-between">
            <div className="flex items-center gap-3">
              <TokenIcon symbol={x.token.symbol} size={36} />
              <div>
                <div className="text-sm text-muted">Pool {x.pool} 质押</div>
                <div className="num text-2xl font-semibold">
                  {fmtAmount(x.staked, x.token.decimals)} <span className="text-base text-muted">{x.token.symbol}</span>
                </div>
              </div>
            </div>
            <AddTokenButton token={x.token} />
          </div>
          <div className="mt-4 flex items-center justify-between border-t border-line pt-3 text-sm">
            <span className="flex items-center gap-1.5 text-muted">
              {"locked" in x && x.locked && <Lock className="size-3.5 text-warn" />}
              {x.note}
            </span>
            <span className="num">
              +{fmtAmount(x.reward, p.tokenB.decimals, 6)} <span className="text-muted">{p.tokenB.symbol}</span>
            </span>
          </div>
        </Card>
      ))}
      <Card className="flex flex-col justify-between bg-gradient-to-br from-accent/15 via-panel to-accent-2/10">
        <div>
          <div className="text-sm text-muted">待领取奖励（实时）</div>
          <div className="num mt-1 text-2xl font-semibold">
            {fmtAmount(rA + rB, p.tokenB.decimals, 6)} <span className="text-base text-muted">{p.tokenB.symbol}</span>
          </div>
        </div>
        <div className="mt-4 flex items-center justify-between gap-2">
          <AddTokenButton token={p.tokenB} label />
          <Link href="/" className="rounded-xl bg-accent px-3 py-1.5 text-sm font-medium text-white transition hover:bg-accent/85">
            去领取
          </Link>
        </div>
      </Card>
    </div>
  );
}

function HistoryTable({ p }: { p: Protocol }) {
  const { data, isLoading, error } = useHistory();
  const explorer = targetChain.blockExplorers?.default.url;

  const unit = (i: HistoryItem) => (i.inStakeToken && i.pool === "A" ? p.tokenA : p.tokenB);

  return (
    <Card>
      <CardTitle right={data && <span className="text-xs text-muted">共 {data.length} 条</span>}>操作记录</CardTitle>

      {error ? (
        <p className="py-8 text-center text-sm text-bad">读取链上记录失败：{error.message.split("\n")[0]}</p>
      ) : isLoading || !data ? (
        <div className="space-y-2">
          {[0, 1, 2].map((i) => (
            <Skeleton key={i} className="h-12" />
          ))}
        </div>
      ) : data.length === 0 ? (
        <p className="py-10 text-center text-sm text-muted">还没有操作记录，去「质押」页开始第一笔吧。</p>
      ) : (
        <div className="-mx-2 overflow-x-auto">
          <table className="w-full min-w-[640px] text-sm">
            <thead>
              <tr className="text-left text-xs text-muted">
                <th className="px-2 pb-2 font-normal">类型</th>
                <th className="px-2 pb-2 font-normal">池子</th>
                <th className="px-2 pb-2 text-right font-normal">金额</th>
                <th className="px-2 pb-2 text-right font-normal">时间</th>
                <th className="px-2 pb-2 text-right font-normal">交易</th>
              </tr>
            </thead>
            <tbody>
              {data.map((i) => {
                const k = KIND[i.kind];
                const t = unit(i);
                const Icon = k.icon;
                return (
                  <tr key={i.id} className="border-t border-line/70">
                    <td className="px-2 py-3">
                      <Badge tone={k.tone}>
                        <Icon className="size-3" /> {k.label}
                      </Badge>
                    </td>
                    <td className="px-2 py-3 text-muted">{i.pool ? `Pool ${i.pool}` : "A + B"}</td>
                    <td className="px-2 py-3 text-right">
                      <div className="num font-medium">
                        {i.inStakeToken ? "" : "+"}
                        {fmtAmount(i.amount, t.decimals)} <span className="text-muted">{t.symbol}</span>
                      </div>
                      {i.kind === "withdraw" && i.extra! > 0n && (
                        <div className="num text-xs text-warn">
                          {i.isEarly ? "提前退出罚金" : "手续费"} {fmtAmount(i.extra, t.decimals)}
                        </div>
                      )}
                      {i.gross !== undefined && i.gross > i.amount && (
                        <div className="num text-xs text-muted">
                          合约转出 {fmtAmount(i.gross, t.decimals)}，转账税 {fmtAmount(i.gross - i.amount, t.decimals)}
                        </div>
                      )}
                      {i.kind === "emergency" && i.extra! > 0n && (
                        <div className="num text-xs text-muted">保留奖励 {fmtAmount(i.extra, p.tokenB.decimals)}</div>
                      )}
                    </td>
                    <td className="px-2 py-3 text-right text-muted">{i.timestamp ? fmtDate(i.timestamp) : `#${i.blockNumber}`}</td>
                    <td className="px-2 py-3 text-right">
                      {explorer ? (
                        <a
                          href={`${explorer}/tx/${i.txHash}`}
                          target="_blank"
                          rel="noreferrer"
                          className="inline-flex items-center gap-1 font-mono text-xs text-muted hover:text-accent-2"
                        >
                          {shortAddr(i.txHash)} <ExternalLink className="size-3" />
                        </a>
                      ) : (
                        <span className="font-mono text-xs text-muted">{shortAddr(i.txHash)}</span>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </Card>
  );
}
