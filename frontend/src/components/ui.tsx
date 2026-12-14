"use client";

import { Loader2 } from "lucide-react";
import type { ButtonHTMLAttributes, ReactNode } from "react";

export function cn(...parts: (string | false | null | undefined)[]) {
  return parts.filter(Boolean).join(" ");
}

export function Card({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <section
      className={cn(
        "rounded-3xl border border-line bg-panel/80 p-5 shadow-[0_0_0_1px_rgba(255,255,255,0.02)] backdrop-blur",
        className,
      )}
    >
      {children}
    </section>
  );
}

export function CardTitle({ children, right }: { children: ReactNode; right?: ReactNode }) {
  return (
    <div className="mb-4 flex items-center justify-between gap-3">
      <h2 className="text-base font-semibold tracking-tight">{children}</h2>
      {right}
    </div>
  );
}

type Variant = "primary" | "secondary" | "danger" | "ghost";

export function Button({
  variant = "primary",
  loading,
  className,
  children,
  disabled,
  ...props
}: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: Variant; loading?: boolean }) {
  const styles: Record<Variant, string> = {
    primary:
      "bg-gradient-to-r from-accent to-[#9b7bff] text-white shadow-lg shadow-accent/20 hover:brightness-110",
    secondary: "bg-panel-2 text-text border border-line hover:border-accent/60",
    danger: "bg-bad/15 text-bad border border-bad/40 hover:bg-bad/25",
    ghost: "text-muted hover:text-text",
  };
  return (
    <button
      {...props}
      disabled={disabled || loading}
      className={cn(
        "inline-flex h-11 items-center justify-center gap-2 rounded-2xl px-4 text-sm font-semibold transition",
        "disabled:cursor-not-allowed disabled:opacity-40 disabled:shadow-none disabled:brightness-100",
        styles[variant],
        className,
      )}
    >
      {loading && <Loader2 className="size-4 animate-spin" />}
      {children}
    </button>
  );
}

export function Badge({
  tone = "neutral",
  children,
}: {
  tone?: "neutral" | "good" | "warn" | "bad" | "accent";
  children: ReactNode;
}) {
  const tones = {
    neutral: "bg-panel-2 text-muted border-line",
    good: "bg-good/10 text-good border-good/30",
    warn: "bg-warn/10 text-warn border-warn/30",
    bad: "bg-bad/10 text-bad border-bad/30",
    accent: "bg-accent/10 text-[#b3a1ff] border-accent/30",
  };
  return (
    <span className={cn("inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 text-xs font-medium", tones[tone])}>
      {children}
    </span>
  );
}

export function Row({ label, value, hint }: { label: ReactNode; value: ReactNode; hint?: string }) {
  return (
    <div className="flex items-center justify-between gap-4 py-1.5 text-sm">
      <span className="text-muted" title={hint}>
        {label}
      </span>
      <span className="num text-right font-medium">{value}</span>
    </div>
  );
}

export function Tabs<T extends string>({
  value,
  onChange,
  items,
  full,
}: {
  value: T;
  onChange: (v: T) => void;
  items: { value: T; label: string }[];
  full?: boolean;
}) {
  return (
    <div className={cn("rounded-2xl border border-line bg-bg/60 p-1", full ? "grid grid-flow-col auto-cols-fr" : "inline-flex")}>
      {items.map((it) => (
        <button
          key={it.value}
          onClick={() => onChange(it.value)}
          className={cn(
            "rounded-xl px-4 py-1.5 text-sm font-medium transition",
            value === it.value ? "bg-panel-2 text-text shadow" : "text-muted hover:text-text",
          )}
        >
          {it.label}
        </button>
      ))}
    </div>
  );
}

/** 代币图标：用代币符号首字母 + 渐变色，避免依赖外部图片。 */
export function TokenIcon({ symbol, size = 36 }: { symbol: string; size?: number }) {
  const gradients = ["from-[#7c5cff] to-[#22d3ee]", "from-[#f59e0b] to-[#ef4444]", "from-[#10b981] to-[#3b82f6]"];
  const hash = [...symbol].reduce((n, ch) => n + ch.charCodeAt(0), 0);
  const g = gradients[hash % gradients.length];
  return (
    <div
      style={{ width: size, height: size }}
      className={cn("grid shrink-0 place-items-center rounded-full bg-gradient-to-br text-sm font-bold text-white", g)}
    >
      {symbol.slice(0, 1)}
    </div>
  );
}

export function Skeleton({ className }: { className?: string }) {
  return <div className={cn("animate-pulse rounded-xl bg-panel-2", className)} />;
}
