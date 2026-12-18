"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import { Layers } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { targetChain } from "@/config/wagmi";
import { useOperator } from "@/hooks/useOperator";
import { cn } from "./ui";

const NAV = [
  { href: "/", label: "质押" },
  { href: "/portfolio", label: "我的仓位" },
  { href: "/governance", label: "治理" },
] as const;

export function Header() {
  const pathname = usePathname();
  const { isOperator } = useOperator();
  // 运维入口只对运维地址显示；直接打开 /ops 的其他钱包会看到无权限提示
  const nav = isOperator ? [...NAV, { href: "/ops", label: "运维" } as const] : NAV;
  return (
    <header className="sticky top-0 z-20 border-b border-line/60 bg-bg/70 backdrop-blur-xl">
      <div className="mx-auto flex h-16 max-w-7xl items-center justify-between gap-4 px-4">
        <div className="flex items-center gap-6">
          <Link href="/" className="flex items-center gap-2.5">
            <div className="grid size-9 place-items-center rounded-xl bg-gradient-to-br from-accent to-accent-2">
              <Layers className="size-5 text-white" />
            </div>
            <span className="hidden text-lg font-semibold tracking-tight sm:inline">DualPool</span>
          </Link>
          <nav className="flex items-center gap-1 rounded-2xl border border-line bg-panel/60 p-1">
            {nav.map((n) => {
              const active = n.href === "/" ? pathname === "/" : pathname.startsWith(n.href);
              return (
                <Link
                  key={n.href}
                  href={n.href}
                  className={cn(
                    "rounded-xl px-3 py-1.5 text-sm font-medium transition",
                    active ? "bg-panel-2 text-text shadow-sm" : "text-muted hover:text-text",
                  )}
                >
                  {n.label}
                </Link>
              );
            })}
          </nav>
          <span className="hidden rounded-full border border-line px-2 py-0.5 text-xs text-muted lg:inline">
            {targetChain.name}
          </span>
        </div>
        <ConnectButton chainStatus="icon" showBalance={false} accountStatus={{ smallScreen: "avatar", largeScreen: "full" }} />
      </div>
    </header>
  );
}
