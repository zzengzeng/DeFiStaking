"use client";

import { AlertTriangle, Coins, Copy, PauseCircle, ShieldAlert, ShieldOff } from "lucide-react";
import Link from "next/link";
import { useState } from "react";
import { toast } from "sonner";
import { erc20Abi, parseUnits } from "viem";
import { useAccount } from "wagmi";
import { core, faucetEnabled, mockMintAbi, POOL, type PoolId } from "@/config/contracts";
import { useChainTime } from "@/hooks/useChainTime";
import { useOperator } from "@/hooks/useOperator";
import { useProtocol, type Protocol } from "@/hooks/useProtocol";
import { useTx } from "@/hooks/useTx";
import { fmtAmount, fmtDate, fmtDuration, safeParse } from "@/lib/format";
import { effectiveTime, phaseOf, type PoolInfo } from "@/lib/protocol";
import { AmountInput } from "./AmountInput";
import { Badge, Button, Card, CardTitle, Row, Skeleton, Tabs } from "./ui";

const DAY = 86_400n;
/** 本期剩余不足这么久时提醒续期：治理提案要公示 48h，留出余量。 */
const RENEW_WARN = 4n * DAY;

/**
 * 运维面板：只对持有 OPERATOR_ROLE 的钱包开放。
 * 运维地址能做的只有三件事——注资、暂停、开启紧急模式，都不经过时间锁；
 * 改参数、开始发放奖励、解除暂停都要走治理提案。
 */
export function OpsPanel() {
  const { data: p, error } = useProtocol();
  const op = useOperator();
  const now = useChainTime();

  if (!core) return <Card>未找到当前链的部署清单，请先部署合约（本地运行 bash script/local-demo.sh）后重启 npm run dev</Card>;
  if (error) return <Card className="text-bad">读取协议数据失败：{error.message.split("\n")[0]}</Card>;
  if (!op.address) return <Notice title="请先连接运维钱包" body="运维面板只对持有运维权限（OPERATOR_ROLE）的地址开放。" />;
  if (!p || op.isLoading || now === 0n) return <Skeleton className="h-96" />;
  if (!op.isOperator)
    return (
      <Notice
        title="当前钱包没有运维权限"
        body="运维权限由合约里的 OPERATOR_ROLE 决定。请切换到运维地址；如需更换运维地址，要通过 72 小时的超级时间锁提案（setOperator）。"
      />
    );

  return (
    <div className="grid gap-4 lg:grid-cols-5">
      <div className="space-y-4 lg:col-span-3">
        <Budget p={p} now={now} />
        <Fund p={p} />
      </div>
      <div className="space-y-4 lg:col-span-2">
        <Safety p={p} now={now} lastUnpauseTime={op.lastUnpauseTime} repauseCooldown={op.repauseCooldown} />
        <Card>
          <CardTitle>运维权限说明</CardTitle>
          <ul className="space-y-2 text-sm text-muted">
            <li>· 注资、暂停、开启紧急模式：运维地址直接执行，立即生效。</li>
            <li>· 开始发放奖励、解除暂停、修改参数：必须走治理提案，公示 48 小时。</li>
            <li>· 主网上运维地址应是多签钱包（如 Safe），这里的操作会变成多签提案。</li>
          </ul>
        </Card>
      </div>
    </div>
  );
}

function Notice({ title, body }: { title: string; body: string }) {
  return (
    <Card className="flex flex-col items-center gap-3 py-14 text-center">
      <div className="grid size-12 place-items-center rounded-2xl bg-panel-2">
        <ShieldOff className="size-6 text-muted" />
      </div>
      <p className="font-semibold">{title}</p>
      <p className="max-w-md text-sm text-muted">{body}</p>
    </Card>
  );
}

/** 奖励预算：本期发放进度、预算还能撑多久、何时需要续期。 */
function Budget({ p, now }: { p: Protocol; now: bigint }) {
  const eff = effectiveTime(p.state, now);
  return (
    <Card>
      <CardTitle>奖励预算</CardTitle>
      <div className="grid gap-4 sm:grid-cols-2">
        {(["A", "B"] as const).map((k) => (
          <PoolBudget
            key={k}
            name={`Pool ${k}`}
            pool={k === "A" ? p.poolA : p.poolB}
            eff={eff}
            paused={p.state.paused}
            decimals={p.tokenB.decimals}
            symbol={p.tokenB.symbol}
          />
        ))}
      </div>
    </Card>
  );
}

function PoolBudget({
  name,
  pool,
  eff,
  paused,
  decimals,
  symbol,
}: {
  name: string;
  pool: PoolInfo;
  eff: bigint;
  paused: boolean;
  decimals: number;
  symbol: string;
}) {
  const active = pool.rewardRate > 0n && pool.periodFinish > eff;
  // 合约只在有人交互时结算；这里按速率估算到当前时刻（无人质押时这段奖励不发放）
  const settledTo = pool.lastUpdateTime > eff ? eff : pool.lastUpdateTime;
  const accrueEnd = pool.periodFinish < eff ? pool.periodFinish : eff;
  const accrued = pool.totalStaked > 0n && accrueEnd > settledTo ? pool.rewardRate * (accrueEnd - settledTo) : 0n;
  const balance = pool.availableRewards > accrued ? pool.availableRewards - accrued : 0n;
  const left = active ? pool.periodFinish - eff : 0n;
  const stillNeeded = pool.rewardRate * left;
  const surplus = balance > stillNeeded ? balance - stillNeeded : 0n;

  const status = active
    ? paused
      ? { tone: "warn" as const, text: "暂停中" }
      : left < RENEW_WARN
      ? { tone: "warn" as const, text: "即将结束" }
      : { tone: "good" as const, text: "发放中" }
    : { tone: "neutral" as const, text: "未在发放" };

  return (
    <div className="rounded-2xl border border-line bg-bg/40 p-4">
      <div className="mb-2 flex items-center justify-between">
        <span className="font-semibold">{name}</span>
        <Badge tone={status.tone}>{status.text}</Badge>
      </div>
      <Row label="预算余额（估算）" value={`${fmtAmount(balance, decimals)} ${symbol}`} />
      {active ? (
        <>
          <Row label="发放速率" value={`${fmtAmount(pool.rewardRate * DAY, decimals)} ${symbol} / 天`} />
          <Row label="本期结束" value={fmtDate(pool.periodFinish)} />
          <Row label="剩余时间" value={fmtDuration(Number(left))} />
          <Row
            label="本期结束后结余"
            value={`${fmtAmount(surplus, decimals)} ${symbol}`}
            hint="预算余额减去本期剩余要发放的奖励，可用于下一期"
          />
        </>
      ) : (
        <Row label="上一期结束" value={pool.periodFinish > 0n ? fmtDate(pool.periodFinish) : "—"} />
      )}
      {active && paused && <p className="mt-2 text-xs text-warn">暂停期间奖励停止累积，恢复后本期结束时间会相应顺延。</p>}
      {active && !paused && left < RENEW_WARN && (
        <p className="mt-2 flex gap-1.5 text-xs text-warn">
          <AlertTriangle className="mt-0.5 size-3.5 shrink-0" />
          治理提案需公示 48 小时，请尽快注资并提交下一期的排期提案。
        </p>
      )}
      {!active && balance > 0n && (
        <p className="mt-2 text-xs text-muted">预算已到位：提交排期提案并在 48 小时后执行，即可开始发放。</p>
      )}
    </div>
  );
}

/** 注资：授权 + fundRewards；注资后还需走治理排期才会开始发放。 */
function Fund({ p }: { p: Protocol }) {
  const { address } = useAccount();
  const { send, pending } = useTx();
  const [pool, setPool] = useState<"A" | "B">("A");
  const [input, setInput] = useState("");
  const [days, setDays] = useState("30");
  const t = p.tokenB;
  const amount = safeParse(input, t.decimals);
  const tooMuch = amount !== undefined && amount > t.balance;
  const blocked = p.state.paused || p.state.emergencyMode || p.state.shutdownMode;
  const poolId: PoolId = pool === "A" ? POOL.A : POOL.B;
  const duration = /^\d+$/.test(days) && Number(days) >= 1 && Number(days) <= 365 ? Number(days) * 86_400 : undefined;

  async function fund() {
    if (!amount || !core) return;
    if (t.allowance < amount) {
      const ok = await send(`授权 ${t.symbol}`, {
        address: t.address,
        abi: erc20Abi,
        functionName: "approve",
        args: [core.address, amount],
      });
      if (!ok) return;
    }
    const ok = await send(`注资 Pool ${pool}`, { ...core, functionName: "fundRewards", args: [poolId, amount] });
    if (ok) setInput("");
  }

  const cmd = duration
    ? `CALLDATA=$(cast calldata "scheduleRewards(uint8,uint256)" ${poolId} ${duration}) forge script script/gov/Propose.s.sol --rpc-url $SEPOLIA_RPC_URL --private-key $GOV_PROPOSER_PRIVATE_KEY --broadcast`
    : "";

  return (
    <Card>
      <CardTitle
        right={
          <Tabs
            value={pool}
            onChange={setPool}
            items={[
              { value: "A", label: "Pool A" },
              { value: "B", label: "Pool B" },
            ]}
          />
        }
      >
        注资
      </CardTitle>
      <p className="mb-3 text-sm text-muted">
        把 {t.symbol} 转入 Pool {pool} 的奖励预算，立即生效。两个池子都用 {t.symbol} 发奖励。
      </p>
      <AmountInput
        value={input}
        onChange={setInput}
        symbol={t.symbol}
        decimals={t.decimals}
        max={t.balance}
        maxLabel="钱包余额"
        disabled={blocked}
      />
      <div className="mt-3 flex flex-wrap gap-2">
        <Button
          className="flex-1"
          disabled={!amount || tooMuch || blocked}
          loading={pending?.startsWith("授权") || pending?.startsWith("注资")}
          onClick={fund}
        >
          <Coins className="size-4" />
          {blocked
            ? "协议非正常状态，无法注资"
            : tooMuch
              ? "余额不足"
              : amount && t.allowance < amount
                ? "授权并注资"
                : "注资"}
        </Button>
        {faucetEnabled && (
          <Button
            variant="secondary"
            loading={pending === `领取 ${t.symbol}`}
            onClick={() =>
              address &&
              send(`领取 ${t.symbol}`, {
                address: t.address,
                abi: mockMintAbi,
                functionName: "mint",
                args: [address, parseUnits("10000", t.decimals)],
              })
            }
          >
            领取 10,000 测试币
          </Button>
        )}
      </div>

      <div className="mt-5 rounded-2xl border border-line bg-bg/40 p-4">
        <div className="mb-2 flex items-center justify-between gap-3">
          <span className="text-sm font-semibold">下一步：用治理提案开始发放</span>
          <Link href="/governance" className="text-xs text-[#b3a1ff] hover:underline">
            查看治理页
          </Link>
        </div>
        <p className="mb-3 text-xs text-muted">
          注资只是把预算放进合约；要由治理提案人提交 scheduleRewards 提案，公示 48 小时后执行，才会按「预算 ÷ 时长」开始发放。
          当前一期还没结束的池子无法排期。
        </p>
        <div className="mb-2 flex items-center gap-2 text-sm">
          <span className="text-muted">发放时长</span>
          <input
            value={days}
            onChange={(e) => setDays(e.target.value.replace(/\D/g, ""))}
            className="num w-16 rounded-lg border border-line bg-bg/60 px-2 py-1 text-right outline-none focus:border-accent/60"
          />
          <span className="text-muted">天（1–365）</span>
        </div>
        {cmd && (
          <div className="flex items-start gap-2">
            <code className="block flex-1 break-all rounded-xl bg-bg/80 p-3 text-xs text-muted">{cmd}</code>
            <button
              className="rounded-lg p-2 text-muted hover:bg-panel-2 hover:text-text"
              title="复制命令"
              onClick={() => navigator.clipboard.writeText(cmd).then(() => toast.success("已复制"))}
            >
              <Copy className="size-4" />
            </button>
          </div>
        )}
      </div>
    </Card>
  );
}

/** 暂停 / 紧急模式。紧急模式不可撤销，需要输入确认文字。 */
function Safety({
  p,
  now,
  lastUnpauseTime,
  repauseCooldown,
}: {
  p: Protocol;
  now: bigint;
  lastUnpauseTime?: bigint;
  repauseCooldown?: bigint;
}) {
  const { send, pending } = useTx();
  const [confirmPause, setConfirmPause] = useState(false);
  const [confirmText, setConfirmText] = useState("");
  const [showEmergency, setShowEmergency] = useState(false);
  const phase = phaseOf(p.state, now);
  const repauseAt = lastUnpauseTime && repauseCooldown && lastUnpauseTime > 0n ? lastUnpauseTime + repauseCooldown : 0n;
  const inCooldown = repauseAt > now;
  const CONFIRM = "开启紧急模式";

  const phaseLabel = {
    normal: { tone: "good" as const, text: "正常运行" },
    paused: { tone: "warn" as const, text: "已暂停" },
    pauseExpired: { tone: "warn" as const, text: "暂停已超 72 小时" },
    emergency: { tone: "bad" as const, text: "紧急模式" },
    shutdown: { tone: "bad" as const, text: "已停机" },
  }[phase];

  return (
    <Card>
      <CardTitle right={<Badge tone={phaseLabel.tone}>{phaseLabel.text}</Badge>}>安全操作</CardTitle>

      <div className="space-y-3">
        <div className="rounded-2xl border border-line bg-bg/40 p-4">
          <div className="mb-1 flex items-center gap-2 font-semibold">
            <PauseCircle className="size-4 text-warn" /> 暂停协议
          </div>
          <p className="mb-3 text-xs text-muted">
            存取、领奖、复投全部暂停，奖励停止累积。解除暂停要走治理提案；暂停超过 72 小时后，用户可以免手续费取回本金。
          </p>
          {phase !== "normal" ? (
            <p className="text-xs text-muted">协议当前不是正常状态，无需暂停。</p>
          ) : inCooldown ? (
            <p className="text-xs text-warn">刚解除过暂停，{fmtDate(repauseAt)} 之后才能再次暂停。</p>
          ) : confirmPause ? (
            <div className="flex gap-2">
              <Button
                variant="danger"
                className="flex-1"
                loading={pending === "暂停协议"}
                onClick={async () => {
                  if (await send("暂停协议", { ...core!, functionName: "pause" })) setConfirmPause(false);
                }}
              >
                确认暂停
              </Button>
              <Button variant="ghost" onClick={() => setConfirmPause(false)}>
                取消
              </Button>
            </div>
          ) : (
            <Button variant="secondary" className="w-full" onClick={() => setConfirmPause(true)}>
              暂停协议
            </Button>
          )}
        </div>

        <div className="rounded-2xl border border-bad/30 bg-bad/5 p-4">
          <div className="mb-1 flex items-center gap-2 font-semibold text-bad">
            <ShieldAlert className="size-4" /> 紧急模式
          </div>
          <p className="mb-3 text-xs text-muted">
            用于合约出现严重问题时。奖励永久冻结，用户只能取回本金；<span className="text-bad">无法撤销</span>，7
            天后任何人都可以推进协议停机。
          </p>
          {phase === "emergency" || phase === "shutdown" ? (
            <p className="text-xs text-muted">紧急模式已开启。</p>
          ) : !showEmergency ? (
            <Button variant="danger" className="w-full" onClick={() => setShowEmergency(true)}>
              开启紧急模式…
            </Button>
          ) : (
            <div className="space-y-2">
              <p className="text-xs text-muted">
                输入「<span className="text-text">{CONFIRM}</span>」确认：
              </p>
              <input
                value={confirmText}
                onChange={(e) => setConfirmText(e.target.value)}
                className="w-full rounded-xl border border-bad/40 bg-bg/60 px-3 py-2 text-sm outline-none focus:border-bad"
              />
              <div className="flex gap-2">
                <Button
                  variant="danger"
                  className="flex-1"
                  disabled={confirmText !== CONFIRM}
                  loading={pending === "开启紧急模式"}
                  onClick={() => send("开启紧急模式", { ...core!, functionName: "enableEmergencyMode" })}
                >
                  确认开启
                </Button>
                <Button
                  variant="ghost"
                  onClick={() => {
                    setShowEmergency(false);
                    setConfirmText("");
                  }}
                >
                  取消
                </Button>
              </div>
            </div>
          )}
        </div>
      </div>
    </Card>
  );
}
