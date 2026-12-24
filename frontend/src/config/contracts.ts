import type { Address } from "viem";
import { dualPoolAbi } from "@/abi/dualPool";
import { deployment } from "./deployment";

const raw = process.env.NEXT_PUBLIC_CORE_ADDRESS ?? "";

/** Core（DualPoolStaking）地址，来自 deployments/<chainId>.json；本地还没部署时为 undefined，页面会提示先部署。 */
export const coreAddress: Address | undefined = deployment?.core;

export const core = coreAddress ? ({ address: coreAddress, abi: dualPoolAbi } as const) : undefined;

/** 本地 / 测试网可显示"领取测试币"按钮（MockERC20 的 mint 对所有人开放）。 */
export const faucetEnabled = process.env.NEXT_PUBLIC_ENABLE_FAUCET === "true";

export const mockMintAbi = [
  {
    type: "function",
    name: "mint",
    stateMutability: "nonpayable",
    inputs: [
      { name: "to", type: "address" },
      { name: "amount", type: "uint256" },
    ],
    outputs: [],
  },
] as const;

/** 与合约 Pool 枚举一致。 */
export const POOL = { A: 0, B: 1 } as const;
export type PoolId = (typeof POOL)[keyof typeof POOL];
