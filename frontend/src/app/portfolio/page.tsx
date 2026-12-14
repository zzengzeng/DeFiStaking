import type { Metadata } from "next";
import { Portfolio } from "@/components/Portfolio";

export const metadata: Metadata = { title: "我的仓位 · DualPool Staking" };

export default function PortfolioPage() {
  return (
    <>
      <div className="mb-6">
        <h1 className="text-3xl font-semibold tracking-tight">我的仓位</h1>
        <p className="mt-2 text-muted">查看你在两个池子的质押、待领奖励，以及全部链上操作记录。</p>
      </div>
      <Portfolio />
    </>
  );
}
