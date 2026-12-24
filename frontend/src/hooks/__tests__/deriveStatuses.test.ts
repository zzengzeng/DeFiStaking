import { describe, expect, it } from "vitest";
import type { Hash } from "viem";
import { deriveStatuses, type TimelockLog } from "../useGovernance";

const ID_A = "0xaaaa" as Hash;
const TX = (n: number) => `0x${n.toString(16).padStart(64, "0")}` as Hash;

function scheduled(id: Hash, index = 0n, tx?: Hash): TimelockLog {
  return {
    eventName: "CallScheduled",
    args: { id, index } as unknown as Record<string, never>,
    blockNumber: null,
    transactionHash: tx ?? TX(1),
  };
}

function cancelled(id: Hash, tx?: Hash): TimelockLog {
  return {
    eventName: "Cancelled",
    args: { id } as unknown as Record<string, never>,
    blockNumber: null,
    transactionHash: tx ?? TX(1),
  };
}

function executed(id: Hash, index = 0n, tx?: Hash): TimelockLog {
  return {
    eventName: "CallExecuted",
    args: { id, index } as unknown as Record<string, never>,
    blockNumber: null,
    transactionHash: tx ?? TX(1),
  };
}

describe("deriveStatuses", () => {
  it("schedule → cancel → re-schedule: cancelled, pending", () => {
    const logs: TimelockLog[] = [
      scheduled(ID_A, 0n, TX(1)),
      cancelled(ID_A, TX(2)),
      scheduled(ID_A, 0n, TX(3)),
    ];
    const result = deriveStatuses(logs);
    expect(result).toHaveLength(2);
    expect(result[0].status).toBe("cancelled");
    expect(result[1].status).toBe("pending");
  });

  it("3-call batch cancelled: all 3 rows cancelled", () => {
    const logs: TimelockLog[] = [
      scheduled(ID_A, 0n, TX(1)),
      scheduled(ID_A, 1n, TX(1)),
      scheduled(ID_A, 2n, TX(1)),
      cancelled(ID_A, TX(2)),
    ];
    const result = deriveStatuses(logs);
    expect(result).toHaveLength(3);
    expect(result[0].status).toBe("cancelled");
    expect(result[1].status).toBe("cancelled");
    expect(result[2].status).toBe("cancelled");
  });

  it("schedule → execute: executed with correct executedTx", () => {
    const execTx = TX(42);
    const logs: TimelockLog[] = [
      scheduled(ID_A, 0n, TX(1)),
      executed(ID_A, 0n, execTx),
    ];
    const result = deriveStatuses(logs);
    expect(result).toHaveLength(1);
    expect(result[0].status).toBe("executed");
    expect(result[0].executedTx).toBe(execTx);
  });
});
