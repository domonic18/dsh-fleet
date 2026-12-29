import { describe, expect, it } from "vitest";
import { eventsOf, setup, settle, workspaceAndConversation } from "./manager-fixture.js";
import type { SetupCtx } from "./manager-fixture.js";
import type { BroadcastPayload } from "./types.js";

async function runningConversation(ctx: SetupCtx, text = "one") {
  const { conversation } = await workspaceAndConversation(ctx);
  await ctx.manager.prompt(conversation.id, { text });
  await settle();
  const hooks = ctx.calls[0]?.hooks;
  if (hooks === undefined) throw new Error("driver 未拉起");
  return { conversation, hooks, protocol: ctx.calls[0]?.driver.protocol };
}

async function waitFor(cond: () => boolean, tries = 100): Promise<void> {
  for (let i = 0; i < tries && !cond(); i += 1) await new Promise((resolve) => setTimeout(resolve, 5));
}

describe("agents manager prompt queue", () => {
  it("queues while running and drains the head when the turn ends", async () => {
    const ctx = setup();
    const { conversation, hooks, protocol } = await runningConversation(ctx);
    expect(await ctx.manager.prompt(conversation.id, { text: "two" })).toEqual({ ok: true, queued: true });
    expect(ctx.store.getConversation(conversation.id)?.queued?.map((item) => item.text)).toEqual(["two"]);
    expect(protocol?.prompts).toEqual(["one"]);

    hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    if (protocol === undefined) throw new Error("protocol 缺失");
    expect(protocol.prompts).toEqual(["one", "two"]);
    expect(ctx.store.getConversation(conversation.id)?.queued).toBeUndefined();
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("running");
    expect(ctx.calls).toHaveLength(1);
  });

  it("drains queued messages in order across turns and keeps queued attachments", async () => {
    const ctx = setup();
    const { conversation, hooks, protocol } = await runningConversation(ctx);
    const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    const shot = await ctx.attachments.save(conversation.id, { name: "shot.png", mimeType: "image/png", data: png.toString("base64") });
    expect(await ctx.manager.prompt(conversation.id, { text: "two", attachmentIds: [shot.id] })).toEqual({ ok: true, queued: true });
    expect(await ctx.manager.prompt(conversation.id, { text: "three" })).toEqual({ ok: true, queued: true });

    hooks.emit({ type: "turn-end", status: "ok" });
    await waitFor(() => protocol?.prompts.length === 2);
    await settle();
    if (protocol === undefined) throw new Error("protocol 缺失");
    expect(protocol.prompts).toEqual(["one", "two"]);
    expect(protocol.inputs[1]?.attachments?.[0]?.id).toBe(shot.id);
    expect(ctx.store.getConversation(conversation.id)?.queued?.map((item) => item.text)).toEqual(["three"]);

    hooks.emit({ type: "turn-end", status: "ok" });
    await waitFor(() => protocol?.prompts.length === 3);
    expect(protocol.prompts).toEqual(["one", "two", "three"]);
    expect(ctx.store.getConversation(conversation.id)?.queued).toBeUndefined();
  });

  it("cancelled turn clears the queue with a notice; error turns still drain", async () => {
    const ctx = setup();
    const { conversation, hooks, protocol } = await runningConversation(ctx);
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    await ctx.manager.prompt(conversation.id, { text: "two" });
    await ctx.manager.prompt(conversation.id, { text: "three" });

    hooks.emit({ type: "turn-end", status: "cancelled" });
    await settle();
    expect(ctx.store.getConversation(conversation.id)?.queued).toBeUndefined();
    expect(payloads).toContainEqual({ kind: "notice", text: "已取消 2 条排队消息" });
    if (protocol === undefined) throw new Error("protocol 缺失");
    expect(protocol.prompts).toEqual(["one"]);

    await ctx.manager.prompt(conversation.id, { text: "four" });
    await settle();
    hooks.emit({ type: "turn-end", status: "error" });
    await settle();
    expect(protocol.prompts).toEqual(["one", "four"]);
  });

  it("caps the queue at MAX_QUEUE and validates each queued message", async () => {
    const ctx = setup();
    const { conversation } = await runningConversation(ctx);
    for (let i = 0; i < 20; i += 1) {
      expect(await ctx.manager.prompt(conversation.id, { text: `q${i}` })).toEqual({ ok: true, queued: true });
    }
    expect(await ctx.manager.prompt(conversation.id, { text: "overflow" })).toEqual({ ok: false, error: "排队消息已达上限（20 条）" });
    expect(await ctx.manager.prompt(conversation.id, { text: "   " })).toEqual({ ok: false, error: "消息不能为空" });
    expect(ctx.store.getConversation(conversation.id)?.queued).toHaveLength(20);
  });

  it("skips a queued message whose attachment vanished with a notice, then sends the next", async () => {
    const ctx = setup();
    const { conversation, hooks, protocol } = await runningConversation(ctx);
    const note = await ctx.attachments.save(conversation.id, { name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") });
    expect(await ctx.manager.prompt(conversation.id, { text: "two", attachmentIds: [note.id] })).toEqual({ ok: true, queued: true });
    expect(await ctx.manager.prompt(conversation.id, { text: "three" })).toEqual({ ok: true, queued: true });
    expect(await ctx.attachments.remove(conversation.id, note.id)).toBe(true);

    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    hooks.emit({ type: "turn-end", status: "ok" });
    await waitFor(() => protocol?.prompts.length === 2);
    await settle();
    expect(payloads).toContainEqual({ kind: "notice", text: "排队消息发送失败：附件不存在或已移除" });
    if (protocol === undefined) throw new Error("protocol 缺失");
    expect(protocol.prompts).toEqual(["one", "three"]);
    expect(ctx.store.getConversation(conversation.id)?.queued).toBeUndefined();
  });

  it("clearQueue wipes queued messages and reports the count", async () => {
    const ctx = setup();
    const { conversation, hooks, protocol } = await runningConversation(ctx);
    expect(await ctx.manager.clearQueue(conversation.id)).toEqual({ ok: true, cleared: 0 });
    await ctx.manager.prompt(conversation.id, { text: "two" });
    await ctx.manager.prompt(conversation.id, { text: "three" });
    expect(await ctx.manager.clearQueue(conversation.id)).toEqual({ ok: true, cleared: 2 });
    expect(ctx.store.getConversation(conversation.id)?.queued).toBeUndefined();
    expect(await ctx.manager.clearQueue("missing")).toEqual({ ok: false, error: "对话不存在", notFound: true });
    hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    if (protocol === undefined) throw new Error("protocol 缺失");
    expect(protocol.prompts).toEqual(["one"]);
  });

  it("soft delete strips queued messages", async () => {
    const ctx = setup();
    const { conversation } = await runningConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "two" });
    expect(await ctx.manager.deleteConversation(conversation.id)).toEqual({ ok: true });
    const deleted = ctx.store.listDeletedConversations()[0];
    expect(deleted?.queued).toBeUndefined();
    expect(deleted?.status).toBe("idle");
  });

  it("repairStale drops persisted queues so a restart never resumes them", async () => {
    const ctx = setup();
    const { conversation, protocol } = await runningConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "two" });
    await ctx.manager.repairStale();
    await settle();
    if (protocol === undefined) throw new Error("protocol 缺失");
    expect(protocol.prompts).toEqual(["one"]);
    expect(ctx.store.getConversation(conversation.id)?.queued).toBeUndefined();
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("idle");
    expect(eventsOf(ctx, conversation.id).at(-1)).toEqual({ type: "turn-end", status: "cancelled" });
  });
});
