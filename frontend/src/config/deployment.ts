import { getAddress, type Address } from "viem";
import { deployments } from "./deployments.generated";

/** 与 wagmi.ts 的 NEXT_PUBLIC_CHAIN 对应：local = anvil(31337)，sepolia = 11155111 */
const chainId = process.env.NEXT_PUBLIC_CHAIN === "sepolia" ? 11155111 : 31337;
const d = deployments[chainId];

/** 当前链的部署信息，只来自 deployments/<chainId>.json（构建前由 scripts/sync-deployments.mjs 同步）。 */
export const deployment: { chainId: number; core: Address; startBlock: bigint } | undefined = d
  ? { chainId, core: getAddress(d.core), startBlock: BigInt(d.startBlock) }
  : undefined;