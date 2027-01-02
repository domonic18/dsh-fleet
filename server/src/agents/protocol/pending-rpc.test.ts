import { describe, expect, it } from "vitest";
import { createPendingRpc } from "./pending-rpc.js";

describe("createPendingRpc", () => {
  it("allocId 与 send 共用自增序列，take 读取后删除", () => {
    const rpc = createPendingRpc();
    expect(rpc.allocId()).toBe(1);
    expect(rpc.send("initialize")).toBe(2);
    expect(rpc.allocId()).toBe(3);
    expect(rpc.send("resume", { sessionId: "s1" })).toBe(4);
    expect(rpc.take(2)).toEqual({ kind: "initialize" });
    expect(rpc.take(2)).toBeUndefined();
    expect(rpc.take(4)).toEqual({ kind: "resume", params: { sessionId: "s1" } });
    expect(rpc.take(99)).toBeUndefined();
  });

  it("reset 复位编号并清空待回包", () => {
    const rpc = createPendingRpc();
    rpc.send("a");
    rpc.reset();
    expect(rpc.take(1)).toBeUndefined();
    expect(rpc.send("b")).toBe(1);
  });
});
