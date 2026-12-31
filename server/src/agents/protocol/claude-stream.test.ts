import { describe, expect, it } from "vitest";
import type { DeltaField, MetaPatch, Protocol, ProtocolStartOptions } from "../types.js";
import { createClaudeStreamProtocol } from "./claude-stream.js";

interface Written {
  type?: string;
  request_id?: string;
  response?: { response?: unknown };
  [key: string]: unknown;
}

interface TestEvent {
  type: string;
  itemId?: string;
  [key: string]: unknown;
}

interface TestCtx {
  protocol: Protocol;
  written: Written[];
  events: TestEvent[];
  deltas: { itemId: string; field: DeltaField; delta: string }[];
  metas: MetaPatch[];
  line(message: unknown): void;
  types(type: string): TestEvent[];
}

function setup(opts: Partial<ProtocolStartOptions> = {}): TestCtx {
  const written: Written[] = [];
  const events: TestEvent[] = [];
  const deltas: { itemId: string; field: DeltaField; delta: string }[] = [];
  const metas: MetaPatch[] = [];
  const protocol = createClaudeStreamProtocol({
    write: (line) => written.push(JSON.parse(line) as Written),
    emit: (event) => events.push(event as unknown as TestEvent),
    delta: (itemId, field, delta) => deltas.push({ itemId, field, delta }),
    meta: (patch) => metas.push(patch),
  });
  protocol.start({ cwd: "", ...opts });
  return {
    protocol,
    written,
    events,
    deltas,
    metas,
    line: (message) => protocol.handleLine(JSON.stringify(message)),
    types: (type) => events.filter((event) => event.type === type),
  };
}

describe("claude-stream protocol", () => {
  it("writes user messages and reports session/model metadata", () => {
    const ctx = setup();
    ctx.protocol.prompt({ text: "hello" });
    expect(ctx.written[0]).toEqual({ type: "user", message: { role: "user", content: [{ type: "text", text: "hello" }] } });
    ctx.line({ type: "system", subtype: "init", session_id: "sess-1", model: "claude-x" });
    expect(ctx.metas).toEqual([{ sessionRef: "sess-1" }, { model: "claude-x" }]);
  });

  it("附件：图片进 base64 内容块，文件只在文本里追加暂存路径", () => {
    const ctx = setup();
    const png = { id: "a1", name: "shot.png", kind: "image" as const, mimeType: "image/png", size: 3, path: "/stage/a1-shot.png", data: "AAEC" };
    ctx.protocol.prompt({ text: "看看", attachments: [png, { id: "a2", name: "notes.txt", kind: "file", mimeType: "text/plain", size: 5, path: "/stage/a2-notes.txt" }] });
    expect(ctx.written[0]).toEqual({
      type: "user",
      message: {
        role: "user",
        content: [
          { type: "text", text: "看看\nAttached file: /stage/a2-notes.txt" },
          { type: "image", source: { type: "base64", media_type: "image/png", data: "AAEC" } },
        ],
      },
    });
  });

  it("附件只有文件时文本仅剩路径行；图片缺 data 则跳过", () => {
    const ctx = setup();
    ctx.protocol.prompt({ text: "", attachments: [{ id: "a1", name: "notes.txt", kind: "file", mimeType: "text/plain", size: 5, path: "/stage/a1-notes.txt" }] });
    expect(ctx.written[0]).toEqual({ type: "user", message: { role: "user", content: [{ type: "text", text: "Attached file: /stage/a1-notes.txt" }] } });
    ctx.protocol.prompt({ text: "", attachments: [{ id: "a2", name: "shot.png", kind: "image", mimeType: "image/png", size: 3, path: "/stage/a2-shot.png" }] });
    expect(ctx.written[1]).toEqual({ type: "user", message: { role: "user", content: [] } });
  });

  it("streams text and thinking deltas, then finalizes from the assistant message", () => {
    const ctx = setup();
    ctx.line({ type: "stream_event", event: { type: "message_start", message: { id: "msg_1" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_start", index: 0, content_block: { type: "text" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "Hel" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "lo" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_start", index: 1, content_block: { type: "thinking" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_delta", index: 1, delta: { type: "thinking_delta", thinking: "hmm" } } });
    expect(ctx.deltas).toEqual([
      { itemId: "m1b0", field: "text", delta: "Hel" },
      { itemId: "m1b0", field: "text", delta: "lo" },
      { itemId: "m1b1", field: "text", delta: "hmm" },
    ]);
    expect(ctx.types("item-start")).toEqual([
      { type: "item-start", itemId: "m1b0", kind: "assistant" },
      { type: "item-start", itemId: "m1b1", kind: "reasoning" },
    ]);
    ctx.line({
      type: "assistant",
      message: { id: "msg_1", model: "claude-x", content: [{ type: "text", text: "Hello" }, { type: "thinking", thinking: "hmm!" }] },
    });
    expect(ctx.types("item-final")).toEqual([
      { type: "item-final", itemId: "m1b0", patch: { text: "Hello" } },
      { type: "item-final", itemId: "m1b1", patch: { text: "hmm!" } },
    ]);
    expect(ctx.metas).toContainEqual({ model: "claude-x" });
  });

  it("finalizes per-block assistant messages whose content index restarts at zero", () => {
    const ctx = setup();
    ctx.line({ type: "stream_event", event: { type: "message_start", message: { id: "msg_1" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_start", index: 0, content_block: { type: "thinking" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "thinking_delta", thinking: "plan" } } });
    ctx.line({ type: "assistant", message: { id: "msg_1", content: [{ type: "thinking", thinking: "plan!" }] } });
    ctx.line({ type: "stream_event", event: { type: "content_block_start", index: 1, content_block: { type: "text" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_delta", index: 1, delta: { type: "text_delta", text: "done" } } });
    ctx.line({ type: "assistant", message: { id: "msg_1", content: [{ type: "text", text: "done!" }] } });
    expect(ctx.types("item-final")).toEqual([
      { type: "item-final", itemId: "m1b0", patch: { text: "plan!" } },
      { type: "item-final", itemId: "m1b1", patch: { text: "done!" } },
    ]);
  });

  it("handles assistant messages without prior stream events", () => {
    const ctx = setup();
    ctx.line({ type: "assistant", message: { id: "msg_1", content: [{ type: "text", text: "direct" }] } });
    expect(ctx.events).toEqual([
      { type: "item-start", itemId: "m1b0", kind: "assistant" },
      { type: "item-final", itemId: "m1b0", patch: { text: "direct" } },
    ]);
    ctx.line({ type: "assistant", message: { id: "msg_2", content: [{ type: "text", text: "next" }] } });
    expect(ctx.events.slice(2)).toEqual([
      { type: "item-start", itemId: "m2b0", kind: "assistant" },
      { type: "item-final", itemId: "m2b0", patch: { text: "next" } },
    ]);
  });

  it("streams tool_use input and finalizes tool_result", () => {
    const ctx = setup();
    ctx.line({ type: "stream_event", event: { type: "message_start", message: { id: "msg_1" } } });
    ctx.line({
      type: "stream_event",
      event: { type: "content_block_start", index: 0, content_block: { type: "tool_use", id: "tool_1", name: "Bash" } },
    });
    ctx.line({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "input_json_delta", partial_json: '{"cmd":' } } });
    ctx.line({
      type: "assistant",
      message: { id: "msg_1", content: [{ type: "tool_use", id: "tool_1", name: "Bash", input: { command: "ls -la\n# second" } }] },
    });
    expect(ctx.types("item-start")[0]).toEqual({
      type: "item-start",
      itemId: "tool_1",
      kind: "tool",
      toolName: "Bash",
      title: "Bash",
      status: "running",
    });
    expect(ctx.deltas).toEqual([{ itemId: "tool_1", field: "input", delta: '{"cmd":' }]);
    // 流式开始时入参未到，标题先是工具名；全量消息到了补成命令首行，界面不再显示成「Bash：Bash」
    expect(ctx.types("item-update")).toEqual([
      { type: "item-update", itemId: "tool_1", patch: { input: '{"command":"ls -la\\n# second"}', title: "ls -la" } },
    ]);
    ctx.line({
      type: "user",
      message: { content: [{ type: "tool_result", tool_use_id: "tool_1", content: [{ type: "text", text: "file.txt" }] }] },
    });
    expect(ctx.types("item-final")).toEqual([{ type: "item-final", itemId: "tool_1", patch: { status: "done", output: "file.txt" } }]);
    ctx.line({ type: "user", message: { content: [{ type: "tool_result", tool_use_id: "tool_1", is_error: true, content: "boom" }] } });
    expect(ctx.types("item-final")[1]).toEqual({ type: "item-final", itemId: "tool_1", patch: { status: "failed", output: "boom" } });
  });

  it("attaches a diff summary to Edit tool calls without prior stream events", () => {
    const ctx = setup();
    ctx.line({
      type: "assistant",
      message: {
        id: "msg_1",
        content: [
          { type: "tool_use", id: "tool_1", name: "Edit", input: { file_path: "a.ts", old_string: "a", new_string: "b" } },
          { type: "tool_use", id: "tool_2", name: "Edit", input: { old_string: "a", new_string: "b" } },
        ],
      },
    });
    expect(ctx.types("item-start")[0]).toMatchObject({
      type: "item-start",
      itemId: "tool_1",
      diff: { path: "a.ts", oldText: "a", newText: "b" },
    });
    expect(ctx.types("item-start")[1]?.diff).toBeUndefined();
    ctx.line({
      type: "assistant",
      message: { id: "msg_1", content: [{ type: "tool_use", id: "tool_1", name: "Edit", input: { file_path: "a.ts", old_string: "a", new_string: "c" } }] },
    });
    expect(ctx.types("item-update")[0]).toMatchObject({ type: "item-update", itemId: "tool_1", patch: { diff: { newText: "c" } } });
  });

  it("streamed tool_use after a thinking block still gets its diff (full assistant content index differs)", () => {
    const ctx = setup();
    const streamed = (event: Record<string, unknown>) => ctx.line({ type: "stream_event", event });
    streamed({ type: "message_start", message: { id: "msg_1" } });
    streamed({ type: "content_block_start", index: 0, content_block: { type: "thinking", thinking: "" } });
    ctx.line({ type: "assistant", message: { id: "msg_1", content: [{ type: "thinking", thinking: "先写文件" }] } });
    streamed({ type: "content_block_stop", index: 0 });
    streamed({ type: "content_block_start", index: 1, content_block: { type: "tool_use", id: "tool_1", name: "Write", input: {} } });
    streamed({ type: "content_block_delta", index: 1, delta: { type: "input_json_delta", partial_json: '{"file_path":"a.ts","content":"hi"}' } });
    // 真实 CLI 的全量消息只含当前块：tool_use 在 content 下标 0，而非流式下标 1
    ctx.line({
      type: "assistant",
      message: { id: "msg_1", content: [{ type: "tool_use", id: "tool_1", name: "Write", input: { file_path: "a.ts", content: "hi" } }] },
    });
    const updates = ctx.types("item-update");
    expect(updates).toHaveLength(1);
    expect(updates[0]).toMatchObject({ itemId: "tool_1", patch: { diff: { path: "a.ts", oldText: "", newText: "hi" } } });
    expect(ctx.types("item-start").filter((event) => event.itemId === "tool_1")).toHaveLength(1);
    expect(ctx.types("item-start")[1]).toMatchObject({ itemId: "tool_1", kind: "tool", toolName: "Write" });
  });

  it("raises approval cards for can_use_tool and answers allow/deny", () => {
    const ctx = setup();
    ctx.protocol.prompt({ text: "run it" });
    ctx.line({
      type: "control_request",
      request_id: "req-1",
      request: { subtype: "can_use_tool", tool_name: "Bash", display_name: "运行命令", input: { command: "ls" }, description: "需要执行" },
    });
    expect(ctx.types("item-start")[0]).toEqual({
      type: "item-start",
      itemId: "approval-req-1",
      kind: "approval",
      requestId: "req-1",
      title: "运行命令",
      options: [
        { id: "allow", label: "允许", kind: "allow_once" },
        { id: "deny", label: "拒绝", kind: "deny" },
      ],
      status: "pending",
      detail: "需要执行",
      input: '{"command":"ls"}',
    });
    expect(ctx.protocol.respond("req-1", { optionId: "allow" })).toEqual({ ok: true });
    expect(ctx.written.at(-1)).toEqual({
      type: "control_response",
      response: {
        subtype: "success",
        request_id: "req-1",
        response: { behavior: "allow", updatedInput: { command: "ls" } },
      },
    });
    expect(ctx.types("item-final")).toEqual([
      { type: "item-final", itemId: "approval-req-1", patch: { status: "resolved", decision: { optionId: "allow", label: "允许" } } },
    ]);
    ctx.line({ type: "control_request", request_id: "req-2", request: { subtype: "can_use_tool", tool_name: "Bash" } });
    expect(ctx.protocol.respond("req-2", { optionId: "deny" })).toEqual({ ok: true });
    expect(ctx.written.at(-1)?.response?.response).toEqual({ behavior: "deny", message: "用户拒绝" });
    expect(ctx.types("item-start")[1]).toMatchObject({ title: "Bash", itemId: "approval-req-2" });
    expect(ctx.protocol.respond("req-2", { optionId: "deny" })).toEqual({ ok: false, error: "未知或已处理的审批请求" });
    expect(ctx.protocol.respond("req-3", { optionId: "allow" })).toEqual({ ok: false, error: "未知或已处理的审批请求" });
    expect(ctx.protocol.respond("missing", { optionId: "other" })).toEqual({ ok: false, error: "未知或已处理的审批请求" });
  });

  it("rejects invalid approval options", () => {
    const ctx = setup();
    ctx.line({ type: "control_request", request_id: "req-1", request: { subtype: "can_use_tool", tool_name: "Bash" } });
    expect(ctx.protocol.respond("req-1", { optionId: "maybe" })).toEqual({ ok: false, error: "审批选项须为 allow 或 deny" });
    expect(ctx.written).toEqual([]);
  });

  it("closes turns with ok, error and cancelled statuses", () => {
    const ctx = setup();
    ctx.protocol.prompt({ text: "one" });
    ctx.line({ type: "stream_event", event: { type: "message_start", message: { id: "m1" } } });
    ctx.line({ type: "stream_event", event: { type: "content_block_start", index: 0, content_block: { type: "text" } } });
    ctx.line({ type: "control_request", request_id: "req-1", request: { subtype: "can_use_tool", tool_name: "Bash" } });
    ctx.line({ type: "result", session_id: "s1", subtype: "success", is_error: false, result: "done" });
    expect(ctx.types("turn-end")).toEqual([{ type: "turn-end", status: "ok" }]);
    expect(ctx.types("item-final").map((event) => event.itemId)).toEqual(["m1b0", "approval-req-1"]);
    ctx.protocol.prompt({ text: "two" });
    ctx.line({ type: "result", session_id: "s1", subtype: "error_during_execution", is_error: true, errors: ["bad thing", "second"] });
    expect(ctx.types("turn-end")[1]).toEqual({ type: "turn-end", status: "error", error: "bad thing; second" });
    ctx.protocol.prompt({ text: "three" });
    ctx.protocol.cancel();
    expect(ctx.written.at(-1)).toEqual({ type: "control_request", request_id: "fleet-interrupt-1", request: { subtype: "interrupt" } });
    ctx.line({ type: "result", session_id: "s1", subtype: "success", is_error: false });
    expect(ctx.types("turn-end")[2]).toEqual({ type: "turn-end", status: "cancelled" });
  });

  it("attaches result usage to turn-end and drops invalid fields", () => {
    const ctx = setup();
    ctx.protocol.prompt({ text: "one" });
    ctx.line({
      type: "result",
      subtype: "success",
      duration_ms: 1500,
      total_cost_usd: 0.012,
      usage: { input_tokens: 10, output_tokens: 20, cache_read_input_tokens: 5, cache_creation_input_tokens: 3 },
    });
    expect(ctx.types("turn-end")[0]).toEqual({
      type: "turn-end",
      status: "ok",
      usage: { durationMs: 1500, inputTokens: 10, outputTokens: 20, cacheReadTokens: 5, cacheCreationTokens: 3, costUsd: 0.012 },
    });
    ctx.protocol.prompt({ text: "two" });
    ctx.line({ type: "result", subtype: "success", duration_ms: -1, usage: { input_tokens: "x", output_tokens: 7 } });
    expect(ctx.types("turn-end")[1]).toEqual({ type: "turn-end", status: "ok", usage: { outputTokens: 7 } });
    ctx.protocol.prompt({ text: "three" });
    ctx.line({ type: "result", subtype: "success", usage: { input_tokens: Number.NaN } });
    expect(ctx.types("turn-end")[2]).toEqual({ type: "turn-end", status: "ok" });
  });

  it("picks error text from result or subtype", () => {
    const ctx = setup();
    ctx.protocol.prompt({ text: "one" });
    ctx.line({ type: "result", subtype: "error_max_turns", is_error: true, result: "too many" });
    expect(ctx.types("turn-end")[0]).toEqual({ type: "turn-end", status: "error", error: "too many" });
    ctx.protocol.prompt({ text: "two" });
    ctx.line({ type: "result", subtype: "error_unknown", is_error: true });
    expect(ctx.types("turn-end")[1]).toEqual({ type: "turn-end", status: "error", error: "error_unknown" });
  });

  it("ignores cancel when idle and tolerates bad lines", () => {
    const ctx = setup();
    ctx.protocol.cancel();
    expect(ctx.written).toEqual([]);
    ctx.protocol.handleLine("not json");
    ctx.protocol.handleLine("123");
    ctx.protocol.handleLine(JSON.stringify({ type: "mystery" }));
    ctx.protocol.handleLine(JSON.stringify({ type: "assistant", message: { content: [{ type: "text", text: "" }] } }));
    expect(ctx.events).toEqual([]);
  });

  it("resets state on start with a session ref", () => {
    const ctx = setup({ sessionRef: "old-sess" });
    ctx.line({ type: "system", subtype: "init", session_id: "old-sess" });
    expect(ctx.metas).toEqual([]);
    expect(ctx.protocol.respond("unknown", { optionId: "allow" })).toEqual({ ok: false, error: "未知或已处理的审批请求" });
  });
});
