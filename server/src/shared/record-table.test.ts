import { describe, expect, it, vi } from "vitest";
import { memoryTable } from "../agents/memory-table-fixture.js";
import { createRecordReader } from "./record-table.js";

describe("createRecordReader", () => {
  it("跳过损坏记录且每个坏键只告警一次", async () => {
    const table = memoryTable<{ id: string; n: number }>();
    await table.put("a", { id: "a", n: 1 });
    await table.put("bad", { id: "bad", n: -1 });
    const warn = vi.fn();
    const read = createRecordReader(table, (raw) => ((raw as { n: number }).n < 0 ? ["n 无效"] : []), warn, "IM");
    expect(read()).toEqual([{ id: "a", n: 1 }]);
    expect(read()).toEqual([{ id: "a", n: 1 }]);
    expect(warn).toHaveBeenCalledTimes(1);
    expect(String(warn.mock.calls[0]?.[0])).toContain("IM 记录 bad 损坏，已跳过");
  });
});
