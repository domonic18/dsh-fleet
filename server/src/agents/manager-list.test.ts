import { describe, expect, it } from "vitest";
import { eventsOf, setup, settle, workspaceAndConversation } from "./manager-fixture.js";

describe("agents manager markSeen", () => {
  it("new conversations start seen; a finished turn makes them unseen until markSeen catches up to updatedAt", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    expect(conversation.lastSeenAt).toBe(conversation.updatedAt);

    await ctx.manager.prompt(conversation.id, { text: "hi" });
    await settle();
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    const finished = ctx.store.getConversation(conversation.id);
    if (finished === undefined) throw new Error("conversation 缺失");
    expect(finished.lastSeenAt).toBe(conversation.updatedAt);
    expect(finished.updatedAt > (finished.lastSeenAt ?? "")).toBe(true);

    const seen = await ctx.manager.markSeen(conversation.id);
    expect(seen).toMatchObject({ ok: true, conversation: { lastSeenAt: finished.updatedAt } });
    expect(ctx.store.getConversation(conversation.id)?.lastSeenAt).toBe(finished.updatedAt);

    // 已读不落后时不重复写、不 bump updatedAt、不广播
    const before = eventsOf(ctx, conversation.id).length;
    const again = await ctx.manager.markSeen(conversation.id);
    expect(again).toEqual({ ok: true, conversation: ctx.store.getConversation(conversation.id) });
    expect(eventsOf(ctx, conversation.id)).toHaveLength(before);
    expect(ctx.store.getConversation(conversation.id)?.updatedAt).toBe(finished.updatedAt);
    expect(await ctx.manager.markSeen("missing")).toEqual({ ok: false, error: "对话不存在", notFound: true });
  });

  it("rename marks the conversation seen so the user's own action never shows unread", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    await settle();
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    const renamed = await ctx.manager.renameConversation(conversation.id, "改名");
    expect(renamed.ok).toBe(true);
    expect(renamed.conversation?.lastSeenAt).toBe(renamed.conversation?.updatedAt);
  });
});

describe("agents manager preview", () => {
  it("updates the conversation preview on prompt and again at turn end", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "第一句话\n换行" });
    await settle();
    expect(ctx.store.getConversation(conversation.id)?.preview).toBe("第一句话 换行");

    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "a1", kind: "assistant" });
    hooks.emit({ type: "item-final", itemId: "a1", patch: { text: "已经修好了" } });
    hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    expect(ctx.store.getConversation(conversation.id)?.preview).toBe("已经修好了");
  });
});

describe("agents manager pendingRequests", () => {
  it("counts pending approvals/questions only on running conversations", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    expect(ctx.manager.pendingRequests()).toEqual({});
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "a1", kind: "approval", requestId: "r1", title: "Bash", status: "pending" });
    hooks.emit({ type: "item-start", itemId: "q1", kind: "question", requestId: "r2", questions: [], status: "pending" });
    hooks.emit({ type: "item-final", itemId: "a1", patch: { status: "approved" } });
    hooks.emit({ type: "item-start", itemId: "t1", kind: "tool", toolName: "Read", status: "running" });
    await settle();
    expect(ctx.manager.pendingRequests()).toEqual({ [conversation.id]: 1 });

    hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    expect(ctx.manager.pendingRequests()).toEqual({});
  });
});
