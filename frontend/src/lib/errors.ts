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
  // 账本保护类：正常使用不会遇到，出现说明协议账目异常，交易被保护性拒绝
  InsufficientPending: "协议待付奖励账目不足，领取已被保护性拒绝，请联系运维",
  InsufficientBooked: "协议奖励账本不一致，领取已被保护性拒绝，请联系运维",
  InsufficientCoverage: "质押后合约余额不足以覆盖全部本金，操作已被保护性拒绝",
  InvalidStakeTimestamp: "质押时间记录异常，无法计算手续费，请联系运维",
  // 代币转账类：通常是代币合约有特殊扣款或转账税行为
  PayerDeductionMismatch: "钱包实际扣款与输入数量不一致，该代币可能有特殊扣款机制，交易已拒绝",
  ReceivedExceedsAmount: "合约实际到账数量异常（为 0 或多于转出数量），交易已拒绝",
  VaultDebitMismatch: "合约实际转出数量与应付数量不一致，转账已拒绝",
  InvalidNetReceived: "到账数量异常（为 0 或多于转出数量），转账已拒绝",
  // 运维
  RepauseCooldownActive: "解除暂停后 48 小时内不能再次暂停",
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
