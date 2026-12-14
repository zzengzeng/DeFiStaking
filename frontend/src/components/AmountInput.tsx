"use client";

import { formatUnits } from "viem";
import { fmtAmount } from "@/lib/format";
import { TokenIcon } from "./ui";

export function AmountInput({
  value,
  onChange,
  symbol,
  decimals,
  max,
  maxLabel,
  disabled,
}: {
  value: string;
  onChange: (v: string) => void;
  symbol: string;
  decimals: number;
  max?: bigint;
  maxLabel: string;
  disabled?: boolean;
}) {
  return (
    <div className="rounded-2xl border border-line bg-bg/60 p-4 transition focus-within:border-accent/60">
      <div className="flex items-center gap-3">
        <input
          inputMode="decimal"
          placeholder="0.0"
          value={value}
          disabled={disabled}
          onChange={(e) => {
            const v = e.target.value.replace(",", ".");
            if (/^\d*\.?\d*$/.test(v)) onChange(v);
          }}
          className="num w-full min-w-0 bg-transparent text-3xl font-semibold outline-none placeholder:text-muted/40 disabled:opacity-50"
        />
        <div className="flex shrink-0 items-center gap-2 rounded-full border border-line bg-panel-2 py-1 pl-1 pr-3">
          <TokenIcon symbol={symbol} size={24} />
          <span className="text-sm font-semibold">{symbol}</span>
        </div>
      </div>
      <div className="mt-2 flex items-center justify-between text-xs text-muted">
        <span>
          {maxLabel}：<span className="num">{fmtAmount(max, decimals)}</span>
        </span>
        {max !== undefined && max > 0n && !disabled && (
          <button
            onClick={() => onChange(formatUnits(max, decimals))}
            className="rounded-md px-1.5 py-0.5 font-semibold text-[#b3a1ff] hover:bg-accent/10"
          >
            最大
          </button>
        )}
      </div>
    </div>
  );
}
