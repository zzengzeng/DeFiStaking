import type { Metadata } from "next";
import { OpsPanel } from "@/components/OpsPanel";

export const metadata: Metadata = { title: "运维 · DualPool Staking" };

export default function OpsPage() {
  return (
    <>
      <div className="mb-6">
        <h1 className="text-3xl font-semibold tracking-tight">运维</h1>
        <p className="mt-2 max-w-2xl text-muted">
          只对运维地址开放：给奖励池注资、查看预算还能发放多久，以及在出现问题时暂停协议或开启紧急模式。
        </p>
      </div>
      <OpsPanel />
    </>
  );
}
