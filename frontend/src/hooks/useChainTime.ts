"use client";

import { useEffect, useRef, useState } from "react";
import { useBlock } from "wagmi";

/**
 * 链上"当前时间"（秒）。合约里的锁仓、冷却、暂停超时都按 block.timestamp 计算，
 * 而本地链可能被快进过（evm_increaseTime），所以不能直接用电脑时间：
 * 用最新区块时间与本地时间的差值做校准，再每秒自增，倒计时才会准确。
 */
export function useChainTime(): bigint {
  const { data: block } = useBlock({ watch: true });
  const blockTs = block ? Number(block.timestamp) : 0;
  const blockRef = useRef(blockTs);
  const offsetRef = useRef(0);
  const [now, setNow] = useState(0); // 0 = 尚未挂载，避免在渲染/预渲染阶段读取 Date.now()

  useEffect(() => {
    blockRef.current = blockTs;
  }, [blockTs]);

  useEffect(() => {
    const update = () => {
      const local = Math.floor(Date.now() / 1000);
      // 只向前校准：区块时间落后于本地时间时（链上无新区块），以本地时间推进
      if (blockRef.current) offsetRef.current = Math.max(offsetRef.current, blockRef.current - local);
      setNow(local + offsetRef.current);
    };
    update();
    const id = setInterval(update, 1000);
    return () => clearInterval(id);
  }, []);

  return BigInt(Math.max(now, blockTs));
}
