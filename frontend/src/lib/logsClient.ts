import { createPublicClient, http, type PublicClient } from "viem";
import { logsRpcUrl, targetChain } from "@/config/wagmi";

/** 专用于 eth_getLogs / getBlock 的只读客户端（见 config/wagmi.ts 的 logsRpcUrl）。 */
export const logsClient = createPublicClient({
  chain: targetChain,
  transport: http(logsRpcUrl, { batch: true }),
}) as PublicClient;
