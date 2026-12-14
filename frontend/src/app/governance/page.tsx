import type { Metadata } from "next";
import { Governance } from "@/components/Governance";

export const metadata: Metadata = { title: "治理 · DualPool Staking" };

export default function GovernancePage() {
  return (
    <>
      <div className="mb-6">
        <h1 className="text-3xl font-semibold tracking-tight">治理</h1>
        <p className="mt-2 max-w-2xl text-muted">
          所有参数修改都先在时间锁上公示，到期后才能生效。这里列出待生效的提案和协议当前参数。
        </p>
      </div>
      <Governance />
    </>
  );
}
