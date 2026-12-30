import { describe, expect, it } from "vitest";
import { settle, setup, workspaceAndConversation } from "./manager-fixture.js";
import type { BroadcastPayload } from "./types.js";

// 已有对话记录的改动必须排在事件链上：链外的读-改-写会带着旧快照盖掉回合收尾刚写的状态。
// 这里扣住「带着 running 的置顶 / 改名写入」模拟链外写入落到收尾之后，逼出丢更新
async function editDuringTurnEnd(edit: "pin" | "rename"): Promise<void> {
  const ctx = setup();
  const { conversation } = await workspaceAndConversation(ctx);
  await ctx.manager.prompt(conversation.id, { text: "long" });
  await settle();
  expect(ctx.store.getConversation(conversation.id)?.status).toBe("running");

  const table = ctx.tables.conversations;
  const put = table.put;
  let release: (() => void) | undefined;
  table.put = async (key, value) => {
    const staleWrite = edit === "pin" ? value.pinned === true : value.title === "收尾途中改名";
    if (value.status === "running" && staleWrite) {
      await new Promise<void>((resolve) => {
        release = resolve;
      });
    }
    await put(key, value);
  };
  const hooks = ctx.calls[0]?.hooks;
  if (hooks === undefined) throw new Error("driver 未拉起");
  hooks.emit({ type: "turn-end", status: "ok" });
  const editing =
    edit === "pin"
      ? ctx.manager.pinConversation(conversation.id, true)
      : ctx.manager.renameConversation(conversation.id, "收尾途中改名");
  await settle();
  release?.();
  const result = await editing;
  expect(result.ok).toBe(true);
  expect(result.conversation?.status).toBe("idle");
  expect(ctx.store.getConversation(conversation.id)).toMatchObject({
    status: "idle",
    ...(edit === "pin" ? { pinned: true } : { title: "收尾途中改名" }),
  });
}

describe("对话记录改动与事件链", () => {
  it("回合收尾的同时置顶：最终是 已置顶 + 空闲，不会被旧快照盖回运行中", async () => {
    await editDuringTurnEnd("pin");
  });

  it("回合收尾的同时改名：标题落下、状态仍是空闲", async () => {
    await editDuringTurnEnd("rename");
  });

  it("删除对话广播的提示带 code：客户端据此停流，不认文案", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (payload) => payloads.push(payload));
    await ctx.manager.deleteConversation(conversation.id);
    expect(payloads).toContainEqual({ kind: "notice", text: "对话已删除", code: "deleted" });
  });
});
