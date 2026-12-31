import { existsSync } from "node:fs";
import { describe, expect, it, vi } from "vitest";
import { eventsOf, expectOk, setup, settle, workspaceAndConversation } from "./manager-fixture.js";
import type { SetupCtx } from "./manager-fixture.js";
import type { BroadcastPayload } from "./types.js";

async function forceRunning(ctx: SetupCtx, conversationId: string): Promise<void> {
  const stored = ctx.store.getConversation(conversationId);
  if (stored === undefined) throw new Error("conversation 缺失");
  await ctx.store.putConversation({ ...stored, status: "running" });
}

describe("agents manager cancel and respond", () => {
  it("cancels a running turn and handles a missing runtime", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    expect(ctx.manager.cancel(conversation.id)).toEqual({ ok: false, error: "当前没有运行中的回合" });
    expect(ctx.manager.cancel("missing")).toEqual({ ok: false, error: "对话不存在", notFound: true });
    await ctx.manager.prompt(conversation.id, { text: "long" });
    await settle();
    expect(ctx.manager.cancel(conversation.id)).toEqual({ ok: true });
    expect(ctx.calls[0]?.driver.protocol.cancels).toBe(1);
    ctx.calls[0]?.onExit({ code: null, signal: "SIGTERM" });
    await settle();
    expect(eventsOf(ctx, conversation.id).at(-1)).toEqual({ type: "turn-end", status: "cancelled" });
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("idle");
    await forceRunning(ctx, conversation.id);
    expect(ctx.manager.cancel(conversation.id)).toEqual({ ok: true });
    await settle();
    expect(eventsOf(ctx, conversation.id).at(-1)).toEqual({ type: "turn-end", status: "cancelled" });
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("idle");
  });

  it("kills the process when cancel is not acknowledged within grace", async () => {
    vi.useFakeTimers();
    try {
      const ctx = setup();
      const { conversation } = await workspaceAndConversation(ctx);
      await ctx.manager.prompt(conversation.id, { text: "hang" });
      const payloads: BroadcastPayload[] = [];
      ctx.manager.subscribe(conversation.id, (payload) => payloads.push(payload));
      ctx.manager.cancel(conversation.id);
      await vi.advanceTimersByTimeAsync(4999);
      expect(ctx.calls[0]?.driver.disposed).toBe(false);
      await vi.advanceTimersByTimeAsync(1);
      for (let i = 0; i < 30; i += 1) await Promise.resolve();
      expect(ctx.calls[0]?.driver.disposed).toBe(true);
      expect(payloads).toContainEqual({ kind: "notice", text: "Agent 未响应取消，已终止进程" });
      expect(ctx.store.getConversation(conversation.id)?.status).toBe("idle");
      expect(eventsOf(ctx, conversation.id).at(-1)).toEqual({ type: "turn-end", status: "cancelled" });
    } finally {
      vi.useRealTimers();
    }
  });

  it("进程异常退出：未 final 的条目先补终态（审批 cancelled / 工具 interrupted）再 turn-end，live 流同样顺序", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "go" });
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "t1", kind: "tool", toolName: "Bash" });
    hooks.emit({ type: "item-start", itemId: "p1", kind: "approval", requestId: "req-1", title: "Bash", status: "pending" });
    await settle();
    ctx.calls[0]?.onExit({ code: 1, signal: null });
    await settle();
    expect(eventsOf(ctx, conversation.id).slice(-4)).toEqual([
      expect.objectContaining({ type: "item-start", kind: "error" }),
      { type: "item-final", itemId: "t1", patch: { status: "interrupted" } },
      { type: "item-final", itemId: "p1", patch: { status: "cancelled" } },
      { type: "turn-end", status: "error", error: "Agent 进程退出（code=1）" },
    ]);
    const liveTypes = payloads.flatMap((p) => (p.kind === "event" ? [String((p.event as { type?: unknown }).type)] : []));
    expect(liveTypes.indexOf("item-final")).toBeLessThan(liveTypes.indexOf("turn-end"));
    const items = ctx.manager.snapshot(conversation.id)?.timeline.entries.flatMap((e) => (e.type === "item" ? [e.item] : []));
    expect(items).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ itemId: "t1", status: "interrupted", finished: true }),
        expect.objectContaining({ itemId: "p1", status: "cancelled", finished: true }),
      ]),
    );
  });

  it("运行中刷新：快照里未收尾的条目保持原状，不被标成中断", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "go" });
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "t1", kind: "tool", toolName: "Bash", status: "running" });
    hooks.emit({ type: "item-start", itemId: "p1", kind: "approval", requestId: "req-1", title: "Bash", status: "pending" });
    await settle();
    const items = ctx.manager.snapshot(conversation.id)?.timeline.entries.flatMap((e) => (e.type === "item" ? [e.item] : [])) ?? [];
    const byId = new Map(items.map((item) => [item.itemId, item]));
    expect(byId.get("t1")).toMatchObject({ status: "running" });
    expect(byId.get("t1")?.finished).toBeUndefined();
    expect(byId.get("p1")).toMatchObject({ status: "pending" });
    expect(byId.get("p1")?.finished).toBeUndefined();
  });

  it("取消路径：无运行时取消与取消后进程退出都先把 pending 审批收敛成 cancelled", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "go" });
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "p1", kind: "question", requestId: "req-1", title: "q", status: "pending" });
    await settle();
    ctx.manager.cancel(conversation.id);
    ctx.calls[0]?.onExit({ code: null, signal: "SIGTERM" });
    await settle();
    expect(eventsOf(ctx, conversation.id).slice(-2)).toEqual([
      { type: "item-final", itemId: "p1", patch: { status: "cancelled" } },
      { type: "turn-end", status: "cancelled" },
    ]);

    const { conversation: orphan } = await workspaceAndConversation(ctx);
    await ctx.store.appendEvent({ conversationId: orphan.id, seq: 1, at: "2026-12-28T00:00:00.000Z", event: { type: "user-message", text: "x" } });
    await ctx.store.appendEvent({ conversationId: orphan.id, seq: 2, at: "2026-12-28T00:00:00.000Z", event: { type: "turn-start" } });
    await ctx.store.appendEvent({
      conversationId: orphan.id,
      seq: 3,
      at: "2026-12-28T00:00:00.000Z",
      event: { type: "item-start", itemId: "p2", kind: "approval", requestId: "req-2", title: "Bash", status: "pending" },
    });
    await forceRunning(ctx, orphan.id);
    expect(ctx.manager.cancel(orphan.id)).toEqual({ ok: true });
    await settle();
    expect(eventsOf(ctx, orphan.id).slice(-2)).toEqual([
      { type: "item-final", itemId: "p2", patch: { status: "cancelled" } },
      { type: "turn-end", status: "cancelled" },
    ]);
  });

  it("routes respond decisions to the live runtime protocol", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    expect(ctx.manager.respond(conversation.id, "req-1", { optionId: "allow" })).toEqual({ ok: false, error: "对话未在运行" });
    expect(ctx.manager.respond("missing", "req-1", {})).toEqual({ ok: false, error: "对话不存在", notFound: true });
    await ctx.manager.prompt(conversation.id, { text: "go" });
    expect(ctx.manager.respond(conversation.id, "req-1", { optionId: "allow" })).toEqual({ ok: true });
    expect(ctx.calls[0]?.driver.protocol.responses).toEqual([{ id: "req-1", decision: { optionId: "allow" } }]);
    ctx.manager.dispose();
    expect(ctx.manager.respond(conversation.id, "req-1", { optionId: "allow" })).toEqual({ ok: false, error: "对话未在运行" });
  });
});

describe("agents manager configuration and history", () => {
  it("updates model and permission mode and stops the runtime", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx, { model: "m1", permissionMode: "plan" });
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    await settle();
    expect(await ctx.manager.configureConversation(conversation.id, { model: "m2" })).toEqual({
      ok: false,
      error: "对话运行中，暂不能修改配置",
      conflict: true,
    });
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    const updated = expectOk(
      await ctx.manager.configureConversation(conversation.id, {
        model: "",
        permissionMode: "acceptEdits",
        effort: "high",
      }),
    );
    expect(updated.conversation).not.toHaveProperty("model");
    expect(updated.conversation.permissionMode).toBe("acceptEdits");
    expect(updated.conversation.effort).toBe("high");
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    expect(payloads).toContainEqual({ kind: "status", conversation: updated.conversation });
    expect(await ctx.manager.configureConversation(conversation.id, { permissionMode: "bogus" })).toEqual({
      ok: false,
      error: "无效的权限模式",
    });
    expect(await ctx.manager.configureConversation(conversation.id, { effort: "minimal" })).toEqual({
      ok: false,
      error: "无效的思考深度",
    });
    const cleared = expectOk(await ctx.manager.configureConversation(conversation.id, { effort: "" }));
    expect(cleared.conversation).not.toHaveProperty("effort");
    expect(await ctx.manager.configureConversation(conversation.id, { model: "x".repeat(121) })).toEqual({
      ok: false,
      error: "模型名过长",
    });
    expect(await ctx.manager.configureConversation("missing", {})).toEqual({ ok: false, error: "对话不存在", notFound: true });
  });

  it("模型或档位变更后清掉 CLI 上报的实际模型，只改权限模式时保留", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx, { model: "m1" });
    await forceRunning(ctx, conversation.id);
    await ctx.store.putConversation({ ...ctx.store.getConversation(conversation.id)!, status: "idle", resolvedModel: "claude-old" });
    const permissionOnly = expectOk(await ctx.manager.configureConversation(conversation.id, { permissionMode: "acceptEdits" }));
    expect(permissionOnly.conversation.resolvedModel).toBe("claude-old");
    const switched = expectOk(await ctx.manager.configureConversation(conversation.id, { model: "m2" }));
    expect(switched.conversation).not.toHaveProperty("resolvedModel");
    await ctx.store.putConversation({ ...ctx.store.getConversation(conversation.id)!, resolvedModel: "claude-old" });
    const effort = expectOk(await ctx.manager.configureConversation(conversation.id, { effort: "high" }));
    expect(effort.conversation).not.toHaveProperty("resolvedModel");
  });

  it("拉起进程时建好本对话的附件暂存目录并交给驱动", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    const before = ctx.attachments.ensureStagingDir(conversation.id);
    expect(existsSync(String(before))).toBe(true);
    await ctx.manager.prompt(conversation.id, { text: "go" });
    expect(ctx.calls[0]?.extraDirs).toEqual([before]);
    expect(ctx.attachments.ensureStagingDir("../escape")).toBeUndefined();
  });

  it("renames conversations with length validation", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    expect(await ctx.manager.renameConversation(conversation.id, "  ")).toEqual({ ok: false, error: "标题须为 1-200 字符" });
    expect(await ctx.manager.renameConversation(conversation.id, "x".repeat(201))).toEqual({
      ok: false,
      error: "标题须为 1-200 字符",
    });
    expect(await ctx.manager.renameConversation("missing", "t")).toEqual({ ok: false, error: "对话不存在", notFound: true });
    const renamed = await ctx.manager.renameConversation(conversation.id, "  renamed  ");
    expect(renamed).toMatchObject({ ok: true, conversation: { title: "renamed" } });
    expect(ctx.store.getConversation(conversation.id)?.title).toBe("renamed");
  });

  it("snapshots persisted events and timeline with since filtering", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "hello" });
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "c1", kind: "assistant" });
    hooks.emit({ type: "item-final", itemId: "c1", patch: { text: "hi back" } });
    hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    expect(ctx.manager.snapshot("missing")).toBeUndefined();
    const snap = ctx.manager.snapshot(conversation.id);
    expect(snap?.conversation.id).toBe(conversation.id);
    expect(snap?.events).toHaveLength(5);
    expect(snap?.lastSeq).toBe(5);
    expect(snap?.timeline).toEqual({
      turn: "idle",
      entries: [
        { type: "user", text: "hello", origin: "web" },
        { type: "item", item: { itemId: "c1", kind: "assistant", status: "done", text: "hi back", finished: true } },
      ],
    });
    expect(ctx.manager.snapshot(conversation.id, 3)?.events.map((r) => r.seq)).toEqual([4, 5]);
  });

  it("repairs stale running conversations and disposes cleanly", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await forceRunning(ctx, conversation.id);
    await ctx.manager.repairStale();
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("idle");
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    ctx.manager.dispose();
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    ctx.calls[0]?.hooks.delta("c1", "text", "x");
    expect(payloads).toEqual([{ kind: "status", conversation: expect.objectContaining({ status: "running" }) }]);
  });

  it("repairStale：重启前开着的回合补中断通知与 turn-end，pending 审批收敛成 cancelled，已 idle 的不再追加", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    const at = "2026-12-28T00:00:00.000Z";
    await ctx.store.appendEvent({ conversationId: conversation.id, seq: 1, at, event: { type: "user-message", text: "go" } });
    await ctx.store.appendEvent({ conversationId: conversation.id, seq: 2, at, event: { type: "turn-start" } });
    await ctx.store.appendEvent({
      conversationId: conversation.id,
      seq: 3,
      at,
      event: { type: "item-start", itemId: "p1", kind: "approval", requestId: "req-1", title: "Bash", status: "pending" },
    });
    await forceRunning(ctx, conversation.id);
    await ctx.manager.repairStale();
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("idle");
    expect(eventsOf(ctx, conversation.id).slice(-3)).toEqual([
      expect.objectContaining({ type: "item-start", kind: "notice", text: "服务重启，回合被中断" }),
      { type: "item-final", itemId: "p1", patch: { status: "cancelled" } },
      { type: "turn-end", status: "cancelled" },
    ]);
    await ctx.manager.repairStale();
    expect(eventsOf(ctx, conversation.id)).toHaveLength(6);
  });

  it("delivers streamed deltas after the item-start event that precedes them", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    await settle();
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.emit({ type: "item-start", itemId: "m1b0", kind: "assistant" });
    hooks.delta("m1b0", "text", "Hel");
    hooks.delta("m1b0", "text", "lo");
    hooks.emit({ type: "item-final", itemId: "m1b0", patch: { text: "Hello" } });
    await settle();
    expect(payloads.map((p) => (p.kind === "event" ? p.event.type : p.kind))).toEqual(["item-start", "delta", "delta", "item-final"]);
    expect((payloads[0] as { event?: unknown } | undefined)?.event).toEqual({ type: "item-start", itemId: "m1b0", kind: "assistant" });
    expect((payloads[3] as { event?: { type?: string } } | undefined)?.event?.type).toBe("item-final");
  });

  it("surfaces storage failures as notices and errors", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (p) => payloads.push(p));
    const originalTranscriptPut = ctx.tables.transcript.put;
    ctx.tables.transcript.put = async () => {
      throw new Error("disk full");
    };
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    await settle();
    expect(payloads).toContainEqual({ kind: "notice", text: "事件写入存储失败，刷新后可能缺失该条" });
    ctx.tables.transcript.put = originalTranscriptPut;
    ctx.calls[0]?.hooks.meta({ sessionRef: "s1" });
    await settle();
    expect(payloads).toContainEqual({ kind: "status", conversation: expect.objectContaining({ agentSessionRef: "s1" }) });
    ctx.tables.conversations.put = async () => {
      throw new Error("disk full");
    };
    ctx.calls[0]?.hooks.meta({ model: "m9" });
    await settle();
    expect(payloads).toContainEqual({ kind: "notice", text: "会话信息写入存储失败" });
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    expect(payloads).toContainEqual({ kind: "notice", text: "对话状态写入失败" });
  });
});
