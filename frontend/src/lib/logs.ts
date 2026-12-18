/**
 * 分段读取链上日志。RPC 对单次 eth_getLogs 的区块范围 / 结果数有上限（各家不同），
 * 所以从部署区块开始按段查询；某段报错时对半拆分重试，直到 MIN_CHUNK 仍失败才抛错。
 */

/** 部署区块：「我的仓位」「治理」页从这里开始读日志（见 deployments/<chainId>.json 的 startBlock）。 */
export const START_BLOCK = BigInt(process.env.NEXT_PUBLIC_START_BLOCK || "0");
const INITIAL_CHUNK = BigInt(process.env.NEXT_PUBLIC_LOG_CHUNK || "50000");
const MIN_CHUNK = 500n;

/** 拆到最小段仍失败：基本可以确定是 RPC 对 eth_getLogs 的范围限制太严。 */
export class LogRangeError extends Error {
  constructor(cause: unknown) {
    super(
      "当前 RPC 不支持按区块范围查询历史日志（常见于免费套餐）。请在 .env.local 设置 NEXT_PUBLIC_LOGS_RPC_URL 为一个支持较大范围 eth_getLogs 的节点。",
      { cause },
    );
    this.name = "LogRangeError";
  }
}

/** 日志查询的 react-query 选项：失败不重试、不再轮询，避免请求风暴。 */
export const logQueryOptions = {
  retry: false,
  refetchInterval: (q: { state: { status: string } }) =>
    q.state.status === "error" ? false : 15_000,
} as const;

async function scanRange<T>(
  fetch: (from: bigint, to: bigint) => Promise<T[]>,
  from: bigint,
  to: bigint,
): Promise<T[]> {
  try {
    return await fetch(from, to);
  } catch (err) {
    // 多数 RPC 的报错是"范围太大 / 结果太多"：对半拆分
    if (to - from < MIN_CHUNK) throw new LogRangeError(err);
    const mid = from + (to - from) / 2n;
    const [l, r] = await Promise.all([
      scanRange(fetch, from, mid),
      scanRange(fetch, mid + 1n, to),
    ]);
    return [...l, ...r];
  }
}

/** 从 START_BLOCK 扫到 latest，按块顺序返回 fetch 的全部结果。 */
export async function scanLogs<T>(
  fetch: (from: bigint, to: bigint) => Promise<T[]>,
  latest: bigint,
): Promise<T[]> {
  const out: T[] = [];
  for (let from = START_BLOCK; from <= latest; from += INITIAL_CHUNK) {
    const end = from + INITIAL_CHUNK - 1n;
    out.push(...(await scanRange(fetch, from, end < latest ? end : latest)));
  }
  return out;
}

/**
 * 批量补齐区块时间（去重，最多 limit 个区块）。
 * 时间只用于显示：某个区块读失败就跳过（界面显示「—」），不让整个列表报错。
 */
export async function blockTimes(
  getTimestamp: (n: bigint) => Promise<bigint>,
  numbers: bigint[],
  limit = 100,
): Promise<Map<bigint, number>> {
  const uniq = [...new Set(numbers)].slice(0, limit);
  const out = new Map<bigint, number>();
  await Promise.all(
    uniq.map(async (n) => {
      try {
        out.set(n, Number(await getTimestamp(n)));
      } catch {
        // 忽略：该条记录不显示时间
      }
    }),
  );
  return out;
}
