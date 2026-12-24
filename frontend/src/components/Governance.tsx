"use client";

import {
  ArrowRight,
  CheckCircle2,
  Clock,
  ExternalLink,
  Landmark,
  ShieldAlert,
  XCircle,
} from "lucide-react";
import { useState } from "react";
import { timelockAbi } from "@/abi/governance";
import { coreAddress } from "@/config/contracts";
import { targetChain } from "@/config/wagmi";
import { useChainTime } from "@/hooks/useChainTime";
import {
  type GovernanceInfo,
  type Proposal,
  statusAt,
  useGovernanceInfo,
  useProposals,
} from "@/hooks/useGovernance";
import { type Protocol, useProtocol } from "@/hooks/useProtocol";
import { useTx } from "@/hooks/useTx";
import {
  fmtAmount,
  fmtDate,
  fmtDuration,
  fmtPercent,
  shortAddr,
} from "@/lib/format";
import { describeProposal } from "@/lib/proposal";
import { Badge, Button, Card, CardTitle, Row, Skeleton, Tabs } from "./ui";

const explorer = targetChain.blockExplorers?.default.url;

function AddrLink({
  addr,
  kind = "address",
}: {
  addr: string;
  kind?: "address" | "tx";
}) {
  if (!explorer)
    return <span className="font-mono text-xs">{shortAddr(addr)}</span>;
  return (
    <a
      href={`${explorer}/${kind}/${addr}`}
      target="_blank"
      rel="noreferrer"
      className="inline-flex items-center gap-1 font-mono text-xs text-muted hover:text-accent-2"
    >
      {shortAddr(addr)} <ExternalLink className="size-3" />
    </a>
  );
}

export function Governance() {
  const { data: p } = useProtocol();
  const info = useGovernanceInfo();
  const now = useChainTime();

  if (!coreAddress) return <Card>未找到当前链的部署清单，请先部署合约（本地运行 bash script/local-demo.sh）后重启 npm run dev</Card>;
  if (!p || !info) {
    return (
      <div className="space-y-4">
        <Skeleton className="h-40" />
        <Skeleton className="h-72" />
      </div>
    );
  }

  return (
    <div className="space-y-4">
      <HowItWorks info={info} />
      <Proposals p={p} info={info} now={now} />
      <div className="grid gap-4 lg:grid-cols-2">
        <Params p={p} info={info} />
        <Structure info={info} />
      </div>
    </div>
  );
}

function HowItWorks({ info }: { info: GovernanceInfo }) {
  const [gov, sup] = info.timelocks;
  const steps = [
    { title: "提案", body: "治理多签在时间锁上排期一笔参数修改" },
    {
      title: `公示 ${fmtDuration(Number(gov.delay))}`,
      body: "所有人都能在本页看到改动内容，不认可可以先撤资",
    },
    { title: "执行", body: "等待期满后任何人都可以执行，修改生效" },
  ];
  return (
    <Card className="bg-gradient-to-br from-accent/10 via-panel to-accent-2/5">
      <div className="flex flex-col gap-5 md:flex-row md:items-center">
        <div className="flex items-center gap-3 md:w-64">
          <div className="grid size-11 shrink-0 place-items-center rounded-2xl bg-accent/15">
            <Landmark className="size-5 text-accent" />
          </div>
          <div className="text-sm text-muted">
            参数修改必须经过时间锁；模块升级、角色变更走{" "}
            {fmtDuration(Number(sup.delay))} 的超级时间锁。
          </div>
        </div>
        <div className="grid flex-1 gap-3 sm:grid-cols-3">
          {steps.map((s, i) => (
            <div
              key={s.title}
              className="relative rounded-2xl border border-line bg-bg/40 p-3"
            >
              <div className="flex items-center gap-2 text-sm font-semibold">
                <span className="grid size-5 place-items-center rounded-full bg-accent/20 text-xs text-[#b3a1ff]">
                  {i + 1}
                </span>
                {s.title}
              </div>
              <p className="mt-1 text-xs leading-relaxed text-muted">
                {s.body}
              </p>
              {i < 2 && (
                <ArrowRight className="absolute -right-3 top-1/2 hidden size-4 -translate-y-1/2 text-muted sm:block" />
              )}
            </div>
          ))}
        </div>
      </div>
    </Card>
  );
}

type Filter = "active" | "all";

function Proposals({
  p,
  info,
  now,
}: {
  p: Protocol;
  info: GovernanceInfo;
  now: bigint;
}) {
  const { data, isLoading, error } = useProposals(info);
  const [filter, setFilter] = useState<Filter>("active");

  const list = (data ?? []).filter(
    (x) => filter === "all" || ["pending", "ready"].includes(statusAt(x, now)),
  );
  const activeCount = (data ?? []).filter((x) =>
    ["pending", "ready"].includes(statusAt(x, now)),
  ).length;

  return (
    <Card>
      <CardTitle
        right={
          <Tabs<Filter>
            value={filter}
            onChange={setFilter}
            items={[
              {
                value: "active",
                label: data ? `待生效 ${activeCount}` : "待生效",
              },
              { value: "all", label: data ? `全部 ${data.length}` : "全部" },
            ]}
          />
        }
      >
        治理提案
      </CardTitle>

      {error ? (
        <p className="py-8 text-center text-sm text-bad">
          读取提案失败：{error.message.split("\n")[0]}
        </p>
      ) : isLoading || !data ? (
        <div className="space-y-2">
          <Skeleton className="h-24" />
          <Skeleton className="h-24" />
        </div>
      ) : list.length === 0 ? (
        <p className="py-10 text-center text-sm text-muted">
          {filter === "active"
            ? "当前没有待生效的提案，协议参数在近期不会变化。"
            : "还没有任何提案。"}
        </p>
      ) : (
        <div className="space-y-3">
          {list.map((x) => (
            <ProposalCard
              key={`${x.timelock}-${x.id}-${x.scheduledTx}`}
              prop={x}
              p={p}
              info={info}
              now={now}
            />
          ))}
        </div>
      )}
    </Card>
  );
}

function ProposalCard({
  prop,
  p,
  info,
  now,
}: {
  prop: Proposal;
  p: Protocol;
  info: GovernanceInfo;
  now: bigint;
}) {
  const { send, pending } = useTx();
  const isBatch = prop.calls.length > 1;
  // 每一步单独描述，再合并：标题用“；”连接，变更逐条列出，风险取最高
  const steps = prop.calls.map((c) => describeProposal({ ...prop, ...c }, p, info));
  const d = isBatch
  ? {
      title: steps.map((s, i) => `${i + 1}. ${s.title}`).join("；"),
      changes: steps.flatMap((s, i) => s.changes.map((c) => ({ ...c, label: `${i + 1}. ${c.label}` }))),
      risk: steps.some((s) => s.risk === "high") ? "high" : steps[0].risk,
    }
  : steps[0];
  const status = statusAt(prop, now);
  const left = prop.eta !== undefined ? prop.eta - Number(now) : 0;
  const total = Number(prop.delay);
  const progress =
    total > 0
      ? Math.min(100, Math.max(0, ((total - left) / total) * 100))
      : 100;
  const active = status === "pending" || status === "ready";

  const badge = {
    pending: (
      <Badge tone="warn">
        <Clock className="size-3" /> 公示中
      </Badge>
    ),
    ready: (
      <Badge tone="accent">
        <Clock className="size-3" /> 可执行
      </Badge>
    ),
    executed: (
      <Badge tone="good">
        <CheckCircle2 className="size-3" /> 已执行
      </Badge>
    ),
    cancelled: (
      <Badge tone="neutral">
        <XCircle className="size-3" /> 已取消
      </Badge>
    ),
  }[status];

  return (
    <div className="rounded-2xl border border-line bg-bg/40 p-4">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <div className="flex flex-wrap items-center gap-2">
            {badge}
            <Badge tone={prop.kind === "super" ? "bad" : "neutral"}>
              {prop.kind === "super" ? "超级时间锁" : "治理时间锁"} ·{" "}
              {fmtDuration(total)}
            </Badge>
            {isBatch && <Badge tone="accent">批量 · {prop.calls.length} 步（整批执行）</Badge>}
            {d.risk === "high" && (
              <Badge tone="bad">
                <ShieldAlert className="size-3" /> 高影响
              </Badge>
            )}
          </div>
          <div className="mt-2 font-semibold">{d.title}</div>
        </div>
        {status === "ready" && (
          <Button
            className="h-9"
            loading={pending === "执行提案"}
            onClick={() =>
              isBatch
                ? send("执行提案", {
                    address: prop.timelock,
                    abi: timelockAbi,
                    functionName: "executeBatch",
                    args: [
                      prop.calls.map((c) => c.target),
                      prop.calls.map((c) => c.value),
                      prop.calls.map((c) => c.data),
                      prop.predecessor,
                      prop.salt,
                    ],
                  })
                : send("执行提案", {
                    address: prop.timelock,
                    abi: timelockAbi,
                    functionName: "execute",
                    args: [prop.target, prop.value, prop.data, prop.predecessor, prop.salt],
                  })
            }
          >
            执行
          </Button>
        )}
      </div>

      {d.changes.some((c) => active || !c.live) && (
        <div className="mt-3 space-y-1.5">
          {d.changes
            .filter((c) => active || !c.live)
            .map((c) => (
              <div
                key={c.label}
                className="flex flex-wrap items-center justify-between gap-2 text-sm"
              >
                <span className="text-muted">{c.label}</span>
                <span className="num flex items-center gap-2">
                  {c.from !== undefined && active && (
                    <>
                      <span className="text-muted line-through decoration-muted/50">
                        {c.from}
                      </span>
                      <ArrowRight className="size-3.5 text-muted" />
                    </>
                  )}
                  <span className="font-medium">{c.to}</span>
                </span>
              </div>
            ))}
        </div>
      )}

      {active && (
        <div className="mt-3">
          <div className="h-1.5 overflow-hidden rounded-full bg-panel-2">
            <div
              className={
                status === "ready" ? "h-full bg-accent" : "h-full bg-warn"
              }
              style={{ width: `${progress}%` }}
            />
          </div>
          <div className="mt-1.5 text-xs text-muted">
            {status === "ready"
              ? "公示期已满，任何人都可以执行"
              : `${fmtDuration(left)} 后可执行（${prop.eta ? fmtDate(prop.eta) : "—"}）`}
          </div>
        </div>
      )}

      <div className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-1 border-t border-line/70 pt-3 text-xs text-muted">
        <span>排期 {prop.scheduledAt ? fmtDate(prop.scheduledAt) : "—"}</span>
        <span className="flex items-center gap-1">
          排期交易 <AddrLink addr={prop.scheduledTx} kind="tx" />
        </span>
        {prop.executedTx && (
          <span className="flex items-center gap-1">
            执行交易 <AddrLink addr={prop.executedTx} kind="tx" />
          </span>
        )}
      </div>
    </div>
  );
}

function Params({ p, info }: { p: Protocol; info: GovernanceInfo }) {
  const A = p.tokenA;
  const B = p.tokenB;
  const cap = (v: bigint, t: typeof A) =>
    v === 0n ? "不限" : `${fmtAmount(v, t.decimals, 0)} ${t.symbol}`;
  const days = (v: bigint) => Number(v) / 86400;
  const rd = (v: bigint) => (v === 0n ? "未设置" : fmtDuration(Number(v)));
  return (
    <Card>
      <CardTitle>当前参数</CardTitle>
      <Row label="Pool B 锁仓期" value={fmtDuration(Number(p.lockDuration))} />
      <Row label="提前退出罚金" value={fmtPercent(p.fees.penaltyFeeBP)} />
      <Row
        label={`提取手续费（<${days(p.fees.feeTier1)} 天）`}
        value={fmtPercent(p.fees.withdrawFeeBP)}
      />
      <Row
        label={`提取手续费（<${days(p.fees.feeTier2)} 天）`}
        value={fmtPercent(p.fees.midTermFeeBP)}
      />
      <Row
        label="最小领取额"
        value={`${fmtAmount(p.minClaimAmount, B.decimals)} ${B.symbol}`}
      />
      <Row
        label="Pool B 最小提前退出额"
        value={`${fmtAmount(p.minEarlyExitAmountB, B.decimals)} ${B.symbol}`}
      />
      <Row
        label="最小质押额 A / B"
        value={`${fmtAmount(p.poolA.minStakeAmount, A.decimals)} ${A.symbol} / ${fmtAmount(p.poolB.minStakeAmount, B.decimals)} ${B.symbol}`}
      />
      <Row
        label="容量上限 A / B"
        value={`${cap(p.poolA.maxTVLCap, A)} / ${cap(p.poolB.maxTVLCap, B)}`}
      />
      <Row
        label="默认奖励周期 A / B"
        value={`${rd(p.poolA.rewardDuration)} / ${rd(p.poolB.rewardDuration)}`}
        hint="排期奖励时未指定时长则使用该值"
      />
      <Row
        label="解除暂停冷却"
        value={fmtDuration(Number(info.unpauseCooldown))}
        hint="合约常量，不可修改"
      />
    </Card>
  );
}

function Structure({ info }: { info: GovernanceInfo }) {
  const [gov, sup] = info.timelocks;
  return (
    <Card>
      <CardTitle>治理结构</CardTitle>
      <Row label="协议合约（Core）" value={<AddrLink addr={coreAddress!} />} />
      <Row
        label="治理入口（Facade）"
        value={<AddrLink addr={info.facade} />}
        hint="Core 唯一的管理员，只接受时间锁调用"
      />
      <Row
        label={`治理时间锁 · ${fmtDuration(Number(gov.delay))}`}
        value={<AddrLink addr={gov.address} />}
        hint="费率、锁仓期、上限、奖励排期等"
      />
      <Row
        label={`超级时间锁 · ${fmtDuration(Number(sup.delay))}`}
        value={<AddrLink addr={sup.address} />}
        hint="模块升级、管理员 / 运维地址变更"
      />
      <Row
        label="手续费接收地址"
        value={<AddrLink addr={info.feeRecipient} />}
      />
      <p className="mt-3 text-xs leading-relaxed text-muted">
        运维地址只能暂停、注资和开启紧急模式，不能修改参数；解除暂停同样要经过治理时间锁。
      </p>
    </Card>
  );
}
