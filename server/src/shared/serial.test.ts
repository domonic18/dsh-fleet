import { describe, expect, it } from "vitest";
import { createSerialQueue } from "./serial.js";

describe("createSerialQueue", () => {
  it("并发任务严格按提交顺序串行执行并返回各自结果", async () => {
    const serial = createSerialQueue();
    const order: string[] = [];
    const results = await Promise.all([
      serial(async () => {
        await new Promise((r) => setTimeout(r, 20));
        order.push("a");
        return 1;
      }),
      serial(() => {
        order.push("b");
        return 2;
      }),
      serial(() => {
        order.push("c");
        return 3;
      }),
    ]);
    expect(order).toEqual(["a", "b", "c"]);
    expect(results).toEqual([1, 2, 3]);
  });

  it("前任务失败不挡后续任务，失败如实 reject 给当次调用方", async () => {
    const serial = createSerialQueue();
    const failed = serial(async () => {
      throw new Error("boom");
    });
    const next = serial(async () => "ok");
    await expect(failed).rejects.toThrow("boom");
    await expect(next).resolves.toBe("ok");
  });
});
