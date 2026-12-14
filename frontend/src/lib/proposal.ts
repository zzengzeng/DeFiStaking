import type { Address } from "viem";
import type { GovernanceInfo, Proposal } from "@/hooks/useGovernance";
import type { Protocol } from "@/hooks/useProtocol";
import { fmtAmount, fmtDuration, fmtPercent, shortAddr } from "./format";

/**
 * 把提案的调用数据翻译成人话：标题 + "当前值 → 新值"。
 * 当前值读自链上，所以已执行的提案显示的"当前值"就是新值本身——只对待生效提案有对比意义。
 */

/** live：反映的是"现在"的链上状态，只对待生效提案有意义，已执行 / 已取消的不显示。 */
export type Change = {
  label: string;
  from?: string;
  to: string;
  live?: boolean;
};
export type Described = {
  title: string;
  changes: Change[];
  risk?: "high" | "medium";
};

const poolOf = (v: unknown) => (Number(v) === 0 ? "A" : "B") as "A" | "B";

export function describeProposal(
  prop: Proposal,
  p: Protocol,
  info: GovernanceInfo,
): Described {
  if (!prop.call) {
    return {
      title: `调用 ${shortAddr(prop.target)}（无法解码）`,
      changes: [{ label: "calldata", to: `${prop.data.slice(0, 10)}…` }],
      risk: "medium",
    };
  }
  const { functionName: fn, args } = prop.call;
  const a = args as readonly unknown[];
  const B = p.tokenB;
  const amtB = (v: unknown) =>
    `${fmtAmount(v as bigint, B.decimals)} ${B.symbol}`;
  const tokenOf = (pool: "A" | "B") => (pool === "A" ? p.tokenA : p.tokenB);
  const amtPool = (pool: "A" | "B", v: unknown) =>
    `${fmtAmount(v as bigint, tokenOf(pool).decimals)} ${tokenOf(pool).symbol}`;
  const pool = (i: number) => p[`pool${poolOf(a[i])}` as "poolA" | "poolB"];
  const dur = (v: unknown) => fmtDuration(Number(v));

  switch (fn) {
    case "setFees":
      return {
        title: "调整 Pool B 提取费率",
        changes: [
          {
            label: "提前退出罚金",
            from: fmtPercent(p.fees.penaltyFeeBP),
            to: fmtPercent(a[0] as bigint),
          },
          {
            label: `提取手续费（<${Number(p.fees.feeTier1) / 86400} 天）`,
            from: fmtPercent(p.fees.withdrawFeeBP),
            to: fmtPercent(a[1] as bigint),
          },
          {
            label: `提取手续费（<${Number(p.fees.feeTier2) / 86400} 天）`,
            from: fmtPercent(p.fees.midTermFeeBP),
            to: fmtPercent(a[2] as bigint),
          },
        ],
      };
    case "setLockDuration":
      return {
        title: "调整 Pool B 锁仓期",
        changes: [
          { label: "锁仓期", from: dur(p.lockDuration), to: dur(a[0]) },
        ],
      };
    case "setMinClaimAmount":
      return {
        title: "调整最小领取额",
        changes: [
          { label: "最小领取额", from: amtB(p.minClaimAmount), to: amtB(a[0]) },
        ],
      };
    case "setMinEarlyExitAmountB":
      return {
        title: "调整 Pool B 最小提前退出额",
        changes: [
          {
            label: "最小提前退出额",
            from: amtB(p.minEarlyExitAmountB),
            to: amtB(a[0]),
          },
        ],
      };
    case "setMaxTVLCap": {
      const k = poolOf(a[0]);
      const cap = (v: bigint) => (v === 0n ? "不限" : amtPool(k, v));
      return {
        title: `调整 Pool ${k} 容量上限`,
        changes: [
          {
            label: "容量上限",
            from: cap(pool(0).maxTVLCap),
            to: cap(a[1] as bigint),
          },
        ],
      };
    }
    case "setMinStakeAmount": {
      const k = poolOf(a[0]);
      return {
        title: `调整 Pool ${k} 最小质押额`,
        changes: [
          {
            label: "最小质押额",
            from: amtPool(k, pool(0).minStakeAmount),
            to: amtPool(k, a[1]),
          },
        ],
      };
    }
    case "setRewardDuration": {
      const k = poolOf(a[0]);
      return {
        title: `调整 Pool ${k} 奖励周期`,
        changes: [
          {
            label: "奖励周期",
            from: dur(pool(0).rewardDuration),
            to: dur(a[1]),
          },
        ],
      };
    }
    case "scheduleRewards": {
      const k = poolOf(a[0]);
      return {
        title: `Pool ${k} 开启新一期奖励`,
        changes: [
          {
            label: "发放时长",
            to:
              a[1] === 0n
                ? `默认周期（${dur(pool(0).rewardDuration)}）`
                : dur(a[1]),
          },
          {
            label: "当前可用预算",
            to: amtB(pool(0).availableRewards),
            live: true,
          },
        ],
      };
    }
    case "cancelRewardSchedule":
      return {
        title: `取消 Pool ${poolOf(a[0])} 的奖励排期`,
        changes: [{ label: "效果", to: "停止后续发放，剩余预算保留" }],
        risk: "medium",
      };
    case "reanchorRewards":
      return { title: `重新锚定 Pool ${poolOf(a[0])} 奖励速率`, changes: [] };
    case "rebalanceBudgets":
      return {
        title: "在两个池子间调拨奖励预算",
        changes: [
          {
            label: `Pool ${poolOf(a[0])} → Pool ${poolOf(a[1])}`,
            to: amtB(a[2]),
          },
        ],
      };
    case "setFeeRecipient":
      return {
        title: "更换手续费接收地址",
        changes: [
          {
            label: "接收地址",
            from: shortAddr(info.feeRecipient),
            to: shortAddr(a[0] as Address),
          },
        ],
        risk: "medium",
      };
    case "setMaxTransferFeeBP":
      return {
        title: "调整代币转账手续费容忍度",
        changes: [
          {
            label: "最大转账费率",
            from: fmtPercent(info.maxTransferFeeBP),
            to: fmtPercent(a[0] as bigint),
          },
        ],
      };
    case "claimFees":
      return {
        title: "提取协议手续费到接收地址",
        changes: [{ label: "接收地址", to: shortAddr(info.feeRecipient) }],
      };
    case "unpause":
      return { title: "解除协议暂停", changes: [] };
    case "resolveBadDebt":
      return {
        title: "偿还坏账",
        changes: [{ label: "偿还金额", to: amtB(a[0]) }],
      };
    case "recoverToken":
      return {
        title: "取回误转入合约的代币",
        changes: [
          { label: "代币", to: shortAddr(a[0] as Address) },
          { label: "接收地址", to: shortAddr(a[1] as Address) },
          { label: "数量（最小单位）", to: String(a[2]) },
        ],
        risk: "medium",
      };
    case "activateShutdown":
      return {
        title: "启动协议停机",
        changes: [{ label: "效果", to: "停止质押，所有人可免手续费退出" }],
        risk: "high",
      };
    case "forceShutdownFinalize":
      return { title: "强制完成停机清算", changes: [], risk: "high" };
    case "setUserModule":
    case "setAdminModule":
      return {
        title:
          fn === "setUserModule"
            ? "更换用户模块（合约逻辑升级）"
            : "更换管理模块（合约逻辑升级）",
        changes: [{ label: "新模块地址", to: shortAddr(a[0] as Address) }],
        risk: "high",
      };
    case "setAdmin":
      return {
        title: a[1] ? "设置管理员" : "移除管理员",
        changes: [{ label: "地址", to: shortAddr(a[0] as Address) }],
        risk: "high",
      };
    case "setOperator":
      return {
        title: a[1]
          ? "设置运维地址（可暂停 / 注资 / 紧急模式）"
          : "移除运维地址",
        changes: [{ label: "地址", to: shortAddr(a[0] as Address) }],
        risk: "high",
      };
    case "transferSuperAdmin":
      return {
        title: "移交超级管理员",
        changes: [{ label: "新超级管理员", to: shortAddr(a[0] as Address) }],
        risk: "high",
      };
    default:
      return {
        title: fn,
        changes: a.map((v, i) => ({ label: `参数 ${i + 1}`, to: String(v) })),
      };
  }
}
