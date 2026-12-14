import { Dashboard } from "@/components/Dashboard";

export default function Home() {
  return (
    <>
      <div className="mb-6">
        <h1 className="text-3xl font-semibold tracking-tight sm:text-4xl">
          双池质押，
          <span className="bg-gradient-to-r from-accent to-accent-2 bg-clip-text text-transparent">持续赚取收益</span>
        </h1>
        <p className="mt-2 max-w-2xl text-muted">
          质押 TokenA 或 TokenB 获得 TokenB 奖励。协议由 48 小时时间锁治理，任何状态下都保留本金退出通道。
        </p>
      </div>
      <Dashboard />
    </>
  );
}
