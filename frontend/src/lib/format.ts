import { formatUnits, parseUnits } from "viem";

/** 把链上整数金额格式化为易读字符串，默认最多 4 位小数，带千分位。 */
export function fmtAmount(value: bigint | undefined, decimals = 18, maxFrac = 4): string {
  if (value === undefined) return "—";
  const n = Number(formatUnits(value, decimals));
  if (n !== 0 && Math.abs(n) < 10 ** -maxFrac) return `<${(10 ** -maxFrac).toFixed(maxFrac)}`;
  return n.toLocaleString("en-US", { maximumFractionDigits: maxFrac });
}

/** 大数字缩写：1.2K / 3.4M。 */
export function fmtCompact(value: bigint | undefined, decimals = 18): string {
  if (value === undefined) return "—";
  const n = Number(formatUnits(value, decimals));
  return n.toLocaleString("en-US", { notation: "compact", maximumFractionDigits: 2 });
}

/** 用户输入 → 链上整数；非法输入返回 undefined。 */
export function safeParse(input: string, decimals = 18): bigint | undefined {
  if (!input || !/^\d*\.?\d*$/.test(input)) return undefined;
  try {
    return parseUnits(input, decimals);
  } catch {
    return undefined;
  }
}

export function fmtPercent(bp: bigint | number): string {
  return `${(Number(bp) / 100).toLocaleString("en-US", { maximumFractionDigits: 2 })}%`;
}

/** 秒数 → "2天 3小时" / "5分 12秒"。 */
export function fmtDuration(seconds: number): string {
  if (seconds <= 0) return "0秒";
  const d = Math.floor(seconds / 86400);
  const h = Math.floor((seconds % 86400) / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  const s = Math.floor(seconds % 60);
  if (d > 0) return h ? `${d}天 ${h}小时` : `${d}天`;
  if (h > 0) return m ? `${h}小时 ${m}分` : `${h}小时`;
  if (m > 0) return s ? `${m}分 ${s}秒` : `${m}分`;
  return `${s}秒`;
}

export function fmtDate(ts: bigint | number): string {
  const n = Number(ts);
  if (!n) return "—";
  return new Date(n * 1000).toLocaleString("zh-CN", { hour12: false });
}

export function shortAddr(a?: string): string {
  return a ? `${a.slice(0, 6)}…${a.slice(-4)}` : "—";
}
