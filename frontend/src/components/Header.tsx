"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import { Layers } from "lucide-react";
import { targetChain } from "@/config/wagmi";

export function Header() {
  return (
    <header className="sticky top-0 z-20 border-b border-line/60 bg-bg/70 backdrop-blur-xl">
      <div className="mx-auto flex h-16 max-w-7xl items-center justify-between px-4">
        <div className="flex items-center gap-2.5">
          <div className="grid size-9 place-items-center rounded-xl bg-gradient-to-br from-accent to-accent-2">
            <Layers className="size-5 text-white" />
          </div>
          <span className="text-lg font-semibold tracking-tight">DualPool</span>
          <span className="ml-2 hidden rounded-full border border-line px-2 py-0.5 text-xs text-muted sm:inline">
            {targetChain.name}
          </span>
        </div>
        <ConnectButton chainStatus="icon" showBalance={false} accountStatus={{ smallScreen: "avatar", largeScreen: "full" }} />
      </div>
    </header>
  );
}
