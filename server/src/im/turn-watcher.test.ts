import { describe, expect, it, vi } from "vitest";
import type { BroadcastListener, BroadcastPayload, TranscriptEvent } from "../agents/types.js";
import { CHAT, fakeAdapter, OWNER } from "./im-fixture.js";
import type { FakeAdapter } from "./im-fixture.js";
import type { Outbox } from "./outbox.js";
import { createTurnWatcher } from "./turn-watcher.js";
import type { TurnWatcher } from "./turn-watcher.js";
import { waitUntil } from "../testing/wait-until.js";

const WAIT = (ms: number): Promise<void> =>
  new Promise((resolve) => {
    setTimeout(resolve, ms);
  });

function harness(overrides: { editMessage?: boolean; maxTextBytes?: number } = {}): {
  adapter: FakeAdapter;
  enqueued: string[];
  send(event: TranscriptEvent): void;
  advance(ms: number): void;
  gone: ReturnType<typeof vi.fn>;
  watcher: TurnWatcher;
  dispose(): void;
} {
  const adapter = fakeAdapter();
  if (overrides.editMessage === false) adapter.capabilities = { ...adapter.capabilities, editMessage: false };
  if (overrides.maxTextBytes !== undefined) adapter.capabilities = { ...adapter.capabilities, maxTextBytes: overrides.maxTextBytes };
  const listeners = new Set<BroadcastListener>();
  const enqueued: string[] = [];
  const outbox = { enqueue: async (_channel: string, _chatId: string, text: string) => void enqueued.push(text) } as unknown as Outbox;
  const gone = vi.fn();
  let clock = 0;
  const watcher = createTurnWatcher({
    adapter,
    host: { subscribe: (_id, listener) => (listeners.add(listener), () => listeners.delete(listener)) },
    outbox,
    chatId: CHAT,
    conversationId: "conv-1",
    now: () => clock,
    onGone: gone,
    statusIntervalMs: 50,
  });
  return {
    adapter,
    enqueued,
    gone,
    watcher,
    send(event) {
      const payload: BroadcastPayload = { kind: "event", seq: 1, at: "2026-01-01T00:00:00.000Z", event };
      for (const listener of listeners) listener(payload);
    },
    advance: (ms) => {
      clock += ms;
    },
    dispose: () => watcher.dispose(),
  };
}

const imMessage: TranscriptEvent = {
  type: "user-message",
  text: "修一下",
  origin: "im",
  originDetail: { channel: "fake", senderId: OWNER, chatId: CHAT, messageId: "m-1" },
};

function tool(itemId: string, toolName: string, title: string): TranscriptEvent {
  return { type: "item-start", itemId, kind: "tool", toolName, title, status: "running" };
}

describe("回合观察", () => {
  it("IM 发起的回合：开场状态、最终答复、收尾折叠", async () => {
    const fx = harness();
    fx.send(imMessage);
    await WAIT(0);
    expect(fx.adapter.statuses).toHaveLength(1);
    expect(fx.adapter.statuses[0]?.text).toBe("已收到，正在处理…");

    fx.send({ type: "item-start", itemId: "a1", kind: "assistant" });
    fx.send({ type: "item-final", itemId: "a1", patch: { text: "第一版" } });
    fx.send({ type: "item-start", itemId: "a2", kind: "assistant" });
    fx.send({ type: "item-final", itemId: "a2", patch: { text: "最终答复" } });
    fx.send({ type: "item-final", itemId: "a2", patch: { status: "done" } });
    fx.send({ type: "turn-end", status: "ok" });
    await WAIT(0);

    expect(fx.enqueued).toEqual(["最终答复"]);
    expect(fx.adapter.statuses[0]?.closed).toBe("已完成 · 1 秒");
    fx.dispose();
  });

  it("别的来源、别的会话发起的回合不投影", async () => {
    const fx = harness();
    fx.send({ type: "user-message", text: "web", origin: "web" });
    fx.send({ type: "user-message", text: "别的会话", origin: "im", originDetail: { channel: "fake", senderId: OWNER, chatId: "oc_other", messageId: "m-2" } });
    fx.send({ type: "item-start", itemId: "a1", kind: "assistant" });
    fx.send({ type: "item-final", itemId: "a1", patch: { text: "答复" } });
    fx.send({ type: "turn-end", status: "ok" });
    await WAIT(0);
    expect(fx.adapter.statuses).toEqual([]);
    expect(fx.enqueued).toEqual([]);
    fx.dispose();
  });

  it("状态行限频：间隔内的变化合并成一次尾随刷新，内容不变不发", async () => {
    const fx = harness();
    fx.send(imMessage);
    await WAIT(0);
    const status = fx.adapter.statuses[0];
    expect(status?.updates).toEqual([]);

    fx.send(tool("t1", "Bash", "ls -la"));
    fx.advance(10);
    fx.send(tool("t2", "Read", "src/index.ts"));
    await waitUntil(() => status?.updates.length === 1);
    expect(status?.updates).toEqual(["正在执行 Read：src/index.ts"]);

    // 下一个间隔：立即更新；同样的内容不再发
    fx.advance(50);
    fx.send(tool("t3", "Grep", "TODO"));
    await WAIT(0);
    expect(status?.updates).toEqual(["正在执行 Read：src/index.ts", "正在执行 Grep：TODO"]);
    fx.send(tool("t4", "Grep", "TODO"));
    await WAIT(80);
    expect(status?.updates).toHaveLength(2);

    fx.send({ type: "turn-end", status: "ok" });
    await WAIT(0);
    expect(status?.closed).toBe("已完成 · 4 个工具调用 · 1 秒");
    fx.dispose();
  });

  it("状态行只取工具名与标题，不带命令参数与输出", async () => {
    const fx = harness();
    fx.send(imMessage);
    await WAIT(0);
    fx.send({ type: "item-start", itemId: "t1", kind: "tool", toolName: "Bash", title: "npm test", input: "{\"command\":\"npm test -- --token=secret\"}", status: "running" });
    await waitUntil(() => fx.adapter.statuses[0]?.updates.length === 1);
    expect(fx.adapter.statuses[0]?.updates).toEqual(["正在执行 Bash：npm test"]);
    fx.dispose();
  });

  it("不能原地更新的通道：只留开场一条状态", async () => {
    const fx = harness({ editMessage: false });
    fx.send(imMessage);
    await WAIT(0);
    fx.send(tool("t1", "Bash", "ls"));
    fx.send({ type: "turn-end", status: "ok" });
    await WAIT(80);
    expect(fx.adapter.statuses).toHaveLength(1);
    expect(fx.adapter.statuses[0]?.updates).toEqual([]);
    expect(fx.adapter.statuses[0]?.closed).toBe("已完成 · 1 个工具调用 · 1 秒");
    fx.dispose();
  });

  it("没有文字回复、失败、取消的收尾文案", async () => {
    const empty = harness();
    empty.send(imMessage);
    empty.send({ type: "turn-end", status: "ok" });
    const failed = harness();
    failed.send(imMessage);
    failed.send({ type: "item-start", itemId: "a1", kind: "assistant" });
    failed.send({ type: "item-final", itemId: "a1", patch: { text: "   " } });
    failed.send({ type: "turn-end", status: "error", error: "进程退出（code=1）\n细节" });
    const cancelled = harness();
    cancelled.send(imMessage);
    cancelled.send({ type: "item-start", itemId: "a1", kind: "assistant" });
    cancelled.send({ type: "item-final", itemId: "a1", patch: { text: "写了一半" } });
    cancelled.send({ type: "turn-end", status: "cancelled" });
    await WAIT(0);

    expect(empty.enqueued).toEqual(["（本回合没有文字回复）"]);
    expect(failed.enqueued).toEqual(["回合失败：进程退出（code=1）"]);
    expect(cancelled.enqueued).toEqual([]);
    expect(cancelled.adapter.statuses[0]?.closed).toBe("已取消 · 1 秒");
    empty.dispose();
    failed.dispose();
    cancelled.dispose();
  });

  it("最终答复按通道的字节上限截断", async () => {
    const fx = harness({ maxTextBytes: 64 });
    fx.send(imMessage);
    fx.send({ type: "item-start", itemId: "a1", kind: "assistant" });
    fx.send({ type: "item-final", itemId: "a1", patch: { text: "中".repeat(200) } });
    fx.send({ type: "turn-end", status: "ok" });
    await WAIT(0);
    const answer = fx.enqueued[0] ?? "";
    expect(Buffer.byteLength(answer, "utf8")).toBeLessThanOrEqual(64);
    expect(answer.endsWith("…（内容过长已截断，全文见 fleet）")).toBe(true);
    expect(answer.startsWith("中中中")).toBe(true);
    fx.dispose();
  });

  it("待应答请求同一时刻只发最早一条，处理掉后再发下一条", async () => {
    const fx = harness();
    fx.send(imMessage);
    const approval = (itemId: string, requestId: string): TranscriptEvent => ({
      type: "item-start",
      itemId,
      kind: "approval",
      requestId,
      title: `审批 ${requestId}`,
      options: [{ id: "allow", label: "允许", kind: "allow" }],
      status: "pending",
    });
    fx.send(approval("ap-1", "r1"));
    fx.send(approval("ap-2", "r2"));
    await WAIT(0);
    expect(fx.adapter.prompts).toHaveLength(1);
    expect(fx.adapter.prompts[0]).toEqual({ kind: "approval", title: "审批 r1", options: [{ id: "allow", label: "允许" }] });

    fx.send({ type: "item-final", itemId: "ap-1", patch: { status: "resolved" } });
    await WAIT(0);
    expect(fx.adapter.prompts).toHaveLength(2);
    expect(fx.adapter.prompts[1]?.title).toBe("审批 r2");
    fx.dispose();
  });

  it("回合在开场状态发出前就结束：状态消息直接收尾", async () => {
    const fx = harness();
    fx.send(imMessage);
    fx.send({ type: "turn-end", status: "ok" });
    await WAIT(0);
    expect(fx.adapter.statuses[0]?.closed).toBe("已完成 · 1 秒");
    expect(fx.adapter.statuses[0]?.updates).toEqual([]);
    fx.dispose();
  });

  it("对话被删除时通知引擎；服务停止时把挂着的状态收尾", async () => {
    const fx = harness();
    fx.send(imMessage);
    await WAIT(0);
    fx.watcher.handle({ kind: "notice", text: "对话已删除", code: "deleted" });
    expect(fx.gone).toHaveBeenCalledTimes(1);
    fx.dispose();
    expect(fx.adapter.statuses[0]?.closed).toBe("服务已停止");
    expect(fx.enqueued).toEqual([]);
  });
});
