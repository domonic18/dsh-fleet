import { describe, expect, it } from "vitest";
import { eventsOf, setup, settle, workspaceAndConversation } from "./manager-fixture.js";
import type { SetupCtx } from "./manager-fixture.js";
import type { BroadcastPayload, ConversationRecord } from "./types.js";

const OLD = "2020-01-01T00:00:00.000Z";

async function age(ctx: SetupCtx, conversationId: string, patch: Partial<ConversationRecord>): Promise<void> {
  const stored = [...ctx.store.listConversations(), ...ctx.store.listDeletedConversations()].find((record) => record.id === conversationId);
  if (stored === undefined) throw new Error("conversation 缺失");
  await ctx.store.putConversation({ ...stored, ...patch });
}

describe("agents manager soft delete and restore", () => {
  it("soft delete hides the conversation but keeps events and attachments; restore brings it back", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    await settle();
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    const staged = await ctx.attachments.save(conversation.id, { name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") });
    const eventCount = eventsOf(ctx, conversation.id).length;
    expect(eventCount).toBeGreaterThan(0);

    expect(await ctx.manager.deleteConversation(conversation.id)).toEqual({ ok: true });
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    expect(ctx.store.getConversation(conversation.id)).toBeUndefined();
    expect(ctx.store.listConversations()).toEqual([]);
    expect(ctx.manager.hasConversation(conversation.id)).toBe(false);
    expect(ctx.manager.snapshot(conversation.id)).toBeUndefined();
    expect(ctx.store.listDeletedConversations()).toEqual([expect.objectContaining({ id: conversation.id, status: "idle", deletedAt: expect.any(String) })]);
    expect(eventsOf(ctx, conversation.id)).toHaveLength(eventCount);
    expect(await ctx.attachments.resolve(conversation.id, staged.id)).toBeDefined();
    expect(payloads).toContainEqual({ kind: "notice", text: "对话已删除", code: "deleted" });
    expect(await ctx.manager.deleteConversation(conversation.id)).toEqual({ ok: false, error: "对话不存在", notFound: true });
    expect(await ctx.manager.prompt(conversation.id, { text: "again" })).toEqual({ ok: false, error: "对话不存在", notFound: true });
    expect(ctx.manager.cancel(conversation.id)).toEqual({ ok: false, error: "对话不存在", notFound: true });
    expect(await ctx.manager.configureConversation(conversation.id, { model: "m" })).toEqual({ ok: false, error: "对话不存在", notFound: true });

    // 删除时 forget 掉了旧订阅者，撤销后的 status 只送给新订阅者
    const restoredPayloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => restoredPayloads.push(p));
    const restored = await ctx.manager.restoreConversation(conversation.id);
    expect(restored.ok).toBe(true);
    const record = restored.conversation;
    if (record === undefined) throw new Error("restore 未返回对话");
    expect(record).not.toHaveProperty("deletedAt");
    expect(record.updatedAt > conversation.updatedAt).toBe(true);
    expect(record.title).toBe("hi");
    expect(ctx.store.getConversation(conversation.id)).toEqual(record);
    expect(ctx.store.listDeletedConversations()).toEqual([]);
    expect(ctx.manager.hasConversation(conversation.id)).toBe(true);
    expect(ctx.manager.snapshot(conversation.id)?.events).toHaveLength(eventCount);
    expect(await ctx.attachments.resolve(conversation.id, staged.id)).toBeDefined();
    expect(restoredPayloads).toEqual([{ kind: "status", conversation: record }]);
    expect(await ctx.manager.restoreConversation("missing")).toEqual({ ok: false, error: "对话不存在", notFound: true });
    await ctx.manager.prompt(conversation.id, { text: "again" });
    expect(ctx.calls).toHaveLength(2);
  });

  it("delete while running closes the turn as cancelled before marking deletedAt", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "go" });
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "p1", kind: "approval", requestId: "req-1", title: "Bash", status: "pending" });
    await settle();
    expect(await ctx.manager.deleteConversation(conversation.id)).toEqual({ ok: true });
    expect(eventsOf(ctx, conversation.id).slice(-2)).toEqual([
      { type: "item-final", itemId: "p1", patch: { status: "cancelled" } },
      { type: "turn-end", status: "cancelled" },
    ]);
    expect(ctx.store.listDeletedConversations()[0]?.status).toBe("idle");
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    expect(await ctx.manager.restoreConversation(conversation.id)).toMatchObject({ ok: true, conversation: { status: "idle" } });
    const turn = ctx.manager.snapshot(conversation.id)?.timeline.turn;
    expect(turn).toBe("idle");
  });

  it("delete right after prompt serializes on the chain and wins without resurrection", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    const pending = ctx.manager.prompt(conversation.id, { text: "hi" });
    expect(await ctx.manager.deleteConversation(conversation.id)).toEqual({ ok: true });
    expect(await pending).toEqual({ ok: true });
    expect(ctx.store.getConversation(conversation.id)).toBeUndefined();
    expect(ctx.store.listDeletedConversations()).toEqual([expect.objectContaining({ id: conversation.id, status: "idle", deletedAt: expect.any(String) })]);
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    expect(eventsOf(ctx, conversation.id).at(-1)).toEqual({ type: "turn-end", status: "cancelled" });
  });
});

describe("agents manager purge and workspace cascade", () => {
  it("purgeExpired hard-deletes soft-deleted records past max age and abandoned empty drafts", async () => {
    const ctx = setup();
    const { conversation: gone } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(gone.id, { text: "hi" });
    await settle();
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    const staged = await ctx.attachments.save(gone.id, { name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") });
    await ctx.manager.deleteConversation(gone.id);

    const { conversation: fresh } = await workspaceAndConversation(ctx);
    await ctx.manager.deleteConversation(fresh.id);
    expect(await ctx.manager.purgeExpired()).toBe(0);
    expect(ctx.store.listDeletedConversations().map((record) => record.id).sort()).toEqual([fresh.id, gone.id].sort());
    expect(await ctx.manager.purgeExpired(0)).toBe(2);
    expect(ctx.store.listDeletedConversations()).toEqual([]);
    expect(eventsOf(ctx, gone.id)).toEqual([]);
    expect(await ctx.attachments.resolve(gone.id, staged.id)).toBeUndefined();

    const { conversation: draft } = await workspaceAndConversation(ctx);
    const { conversation: pinned } = await workspaceAndConversation(ctx);
    const { conversation: named } = await workspaceAndConversation(ctx);
    await ctx.manager.renameConversation(named.id, "named");
    await age(ctx, draft.id, { createdAt: OLD });
    await age(ctx, pinned.id, { createdAt: OLD, pinned: true });
    await age(ctx, named.id, { createdAt: OLD });
    expect(await ctx.manager.purgeExpired()).toBe(1);
    expect(ctx.store.listConversations().map((record) => record.id).sort()).toEqual([named.id, pinned.id].sort());
  });

  it("removing a workspace hard-deletes its soft-deleted conversations too", async () => {
    const ctx = setup();
    const { workspace, conversation: first } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(first.id, { text: "hi" });
    await settle();
    const staged = await ctx.attachments.save(first.id, { name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") });
    await ctx.manager.deleteConversation(first.id);
    const { conversation: second } = await workspaceAndConversation(ctx);
    expect(second.workspaceId).toBe(workspace.id);
    expect(await ctx.manager.removeWorkspace(workspace.id)).toEqual({ ok: true });
    expect(ctx.store.listConversations()).toEqual([]);
    expect(ctx.store.listDeletedConversations()).toEqual([]);
    expect(eventsOf(ctx, first.id)).toEqual([]);
    expect(eventsOf(ctx, second.id)).toEqual([]);
    expect(await ctx.attachments.resolve(first.id, staged.id)).toBeUndefined();
  });
});
