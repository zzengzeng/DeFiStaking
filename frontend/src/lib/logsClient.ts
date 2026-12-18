import { createPublicClient, http, type PublicClient } from "viem";
import { logsRpcUrl, rpcUrl, targetChain } from "@/config/wagmi";

/**
 * 专用于 eth_getLogs / getBlock 的只读客户端（见 config/wagmi.ts 的 logsRpcUrl）。
 * 不开 JSON-RPC batch：部分服务商（如 Infura）对批量请求的响应会缺项，
 * viem 拿到 undefined 后报 "Cannot convert undefined to a BigInt" 或 "Block not found"。
 */
export const logsClient = createPublicClient({
  chain: targetChain,
  // 免费节点按秒限流（HTTP 429）：重试间隔放长一些，别立刻再撞上限
  transport: http(logsRpcUrl, { retryCount: 3, retryDelay: 1000 }),
}) as PublicClient;

/** 主 RPC 的只读客户端，日志节点读区块失败时用来兜底。 */
const mainClient = createPublicClient({
  chain: targetChain,
  transport: http(rpcUrl),
}) as PublicClient;

/** 读区块时间：先用日志节点，失败再用主 RPC。 */
export async function getBlockTimestamp(blockNumber: bigint) {
  try {
    return (await logsClient.getBlock({ blockNumber })).timestamp;
  } catch {
    return (await mainClient.getBlock({ blockNumber })).timestamp;
  }
}
