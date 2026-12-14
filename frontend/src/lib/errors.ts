import { BaseError, ContractFunctionRevertedError, UserRejectedRequestError } from "viem";

/** 合约自定义错误 → 给用户看的说明。未收录的错误显示原始名字。 */
const MESSAGES: Record<string, string> = {
  WrongState: "当前协议状态不允许该操作",
  PausedStatus: "协议已暂停，暂停超过 72 小时后可提取本金和领奖",
  EmergencyStatus: "协议处于紧急模式，请使用紧急提取",
  ContractPaused: "协议已暂停",
  EnforcedPause: "协议已暂停",
  ZeroAmount: "数量不能为 0",
  InvalidAmount: "数量无效或超过你的质押",
  BelowMinStake: "低于最小质押数量",
  CapExceeded: "池子已达到容量上限",
  RewardShareLimit: "超过池子份额上限",
  BelowMinEarlyExitB: "提前退出数量低于最小值",
  BelowMinClaim: "奖励低于最小领取数量，可以先复投或累积后再领",
  ClaimCooldownActive: "领取冷却中（每 24 小时可领取一次）",
  NothingToClaim: "没有可领取的奖励",
  NothingToCompound: "没有可复投的奖励",
  InsufficientLiquidity: "合约当前可支付余额不足",
  NoPayableLiquidity: "当前没有可支付的余额",
  BadDebtExists: "协议存在坏账，普通领取暂停，可使用“全部领取”按比例兑付",
  CatchUpIncomplete: "奖励结算积压过多，请先在“协议信息”中点击“推进结算”",
  NoStake: "你在该池没有本金",
  EmergencyTimeoutNotReached: "紧急模式未满 7 天，还不能推进停机",
  AlreadyShutDown: "协议已停机",
  FeeExceedsCap: "代币转账税超过协议上限",
  PrincipalDeficit: "合约本金余额异常，操作已被保护性拒绝",
  InvariantViolation: "账本校验失败，操作已被保护性拒绝",
  ERC20InsufficientBalance: "钱包余额不足",
  ERC20InsufficientAllowance: "授权额度不足，请先授权",
};

export function errorMessage(err: unknown): string {
  if (err instanceof BaseError) {
    if (err.walk((e) => e instanceof UserRejectedRequestError)) return "你取消了交易";
    const reverted = err.walk((e) => e instanceof ContractFunctionRevertedError);
    if (reverted instanceof ContractFunctionRevertedError) {
      const name = reverted.data?.errorName;
      if (name) return MESSAGES[name] ?? `合约拒绝：${name}`;
      if (reverted.reason) return reverted.reason;
    }
    return err.shortMessage || err.message;
  }
  return err instanceof Error ? err.message : String(err);
}
