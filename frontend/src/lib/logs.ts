import { deployment } from "@/config/deployment";
/**
 * 分段读取链上日志。RPC 对单次 eth_getLogs 的区块范围 / 结果数有上限（各家不同），
 * 所以从部署区块开始按段查询；某段报错时对半拆分重试，直到 MIN_CHUNK 仍失败才抛错。
 */

/** 部署区块：「我的仓位」「治理」页从这里开始读日志，来自 deployments/<chainId>.json 的 startBlock。 */
export const START_BLOCK = deployment?.startBlock ?? 0n;
const INITIAL_CHUNK = BigInt(process.env.NEXT_PUBLIC_LOG_CHUNK || "50000");
const MIN_CHUNK = 500n;

/** 拆到最小段仍失败：多半是 RPC 对 eth_getLogs 的范围或频率限制太严。 */
export class LogRangeError extends Error {
  constructor(cause: unknown) {
    super(
      `当前 RPC 无法查询历史日志（常见于免费套餐的范围或频率限制）。请在 .env.local 设置 NEXT_PUBLIC_LOGS_RPC_URL 为一个支持较大范围 eth_getLogs 的节点。节点返回：${shortMessage(cause)}`,
      { cause },
    );
    this.name = "LogRangeError";
  }
}

function shortMessage(err: unknown) {
  const e = err as { details?: string; shortMessage?: string; message?: string };
  return (e?.details || e?.shortMessage || e?.message || String(err))
    .split("\n")[0]
    .slice(0, 200);
}

/** 日志查询的 react-query 选项：失败不重试、不再轮询，避免请求风暴。 */
export const logQueryOptions = {
  retry: false,
  refetchInterval: (q: { state: { status: string } }) =>
    q.state.status === "error" ? false : 15_000,
} as const;

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** 明确是"范围太大 / 结果太多"的报错：不必重试，直接拆分。限流类报错不算。 */
function isRangeError(err: unknown) {
  const msg = shortMessage(err);
  if (/rate|429|too many requests|throttl|capacity/i.test(msg)) return false;
  return /range|too large|too many results|more than|response size|block limit/i.test(msg);
}

/** 同一段先重试几次（限流、节点抖动多为临时错误），仍失败才交给调用方拆分。 */
async function withRetry<T>(run: () => Promise<T>, attempts = 3): Promise<T> {
  for (let i = 0; ; i++) {
    try {
      return await run();
    } catch (err) {
      if (i + 1 >= attempts || isRangeError(err)) throw err;
      await sleep(800 * 2 ** i);
    }
  }
}

async function scanRange<T>(
  fetch: (from: bigint, to: bigint) => Promise<T[]>,
  from: bigint,
  to: bigint,
): Promise<T[]> {
  try {
    return await withRetry(() => fetch(from, to));
  } catch (err) {
    // 重试后仍失败，多半是"范围太大 / 结果太多"：对半拆分，顺序查询避免并发限流
    if (to - from < MIN_CHUNK) throw new LogRangeError(err);
    const mid = from + (to - from) / 2n;
    const l = await scanRange(fetch, from, mid);
    const r = await scanRange(fetch, mid + 1n, to);
    return [...l, ...r];
  }
}

/** 已扫描过的日志（按 cacheKey）：轮询时只查新出的区块，避免每次从部署区块重扫、耗光免费额度。 */
const scanned = new Map<string, { to: bigint; logs: unknown[] }>();

/**
 * 从 START_BLOCK 扫到 latest，按块顺序返回 fetch 的全部结果。
 * 传 cacheKey 时增量扫描：只查上次之后的新区块（测试网重组极少，这里不处理回滚）。
 */
export async function scanLogs<T>(
  fetch: (from: bigint, to: bigint) => Promise<T[]>,
  latest: bigint,
  cacheKey?: string,
): Promise<T[]> {
  const cached = cacheKey ? scanned.get(cacheKey) : undefined;
  const start = cached ? cached.to + 1n : START_BLOCK;
  const out = cached ? [...(cached.logs as T[])] : [];
  for (let from = start; from <= latest; from += INITIAL_CHUNK) {
    const end = from + INITIAL_CHUNK - 1n;
    out.push(...(await scanRange(fetch, from, end < latest ? end : latest)));
  }
  if (cacheKey) scanned.set(cacheKey, { to: latest, logs: out });
  return out;
}

/** 区块时间不会变，读过就缓存。 */
const timeCache = new Map<bigint, number>();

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
  for (const n of uniq) {
    const known = timeCache.get(n);
    if (known !== undefined) {
      out.set(n, known);
      continue;
    }
    try {
      const t = Number(await getTimestamp(n));
      timeCache.set(n, t);
      out.set(n, t);
    } catch {
      // 忽略：该条记录不显示时间
    }
  }
  return out;
}
