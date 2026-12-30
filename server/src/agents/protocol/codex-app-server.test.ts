import { describe, expect, it } from "vitest";
import { PACKAGE_VERSION } from "../../shared/version.js";
import { APPROVAL_OPTIONS, setup } from "./codex-fixture.js";
import { codexThreadParams } from "./codex-app-server.js";

describe("codexThreadParams", () => {
  it("maps permission modes to approval policy and sandbox", () => {
    expect(codexThreadParams({ cwd: "/w" })).toEqual({ cwd: "/w", approvalPolicy: "on-request", sandbox: "workspace-write" });
    expect(codexThreadParams({ cwd: "/w", model: "m", permissionMode: "read-only" })).toEqual({
      cwd: "/w",
      model: "m",
      approvalPolicy: "never",
      sandbox: "read-only",
    });
    expect(codexThreadParams({ cwd: "/w", permissionMode: "full-access" })).toEqual({
      cwd: "/w",
      approvalPolicy: "never",
      sandbox: "danger-full-access",
    });
    expect(codexThreadParams({ cwd: "/w", permissionMode: "auto" })).toEqual({
      cwd: "/w",
      approvalPolicy: "on-request",
      sandbox: "workspace-write",
    });
  });
});

describe("codex app-server handshake", () => {
  it("initializes, starts a thread and flushes queued prompts", () => {
    const ctx = setup({ cwd: "/w", permissionMode: "read-only" });
    expect(ctx.written[0]).toEqual({
      jsonrpc: "2.0",
      id: 1,
      method: "initialize",
      params: { clientInfo: { name: "dsh-fleet", title: "DSH Fleet", version: PACKAGE_VERSION }, capabilities: { experimentalApi: true } },
    });
    ctx.protocol.prompt({ text: "hi" });
    expect(ctx.written).toHaveLength(1);
    ctx.line({ jsonrpc: "2.0", id: 1, result: {} });
    expect(ctx.written[1]).toEqual({ jsonrpc: "2.0", method: "initialized", params: {} });
    expect(ctx.written[2]).toEqual({
      jsonrpc: "2.0",
      id: 2,
      method: "thread/start",
      params: { cwd: "/w", approvalPolicy: "never", sandbox: "read-only" },
    });
    ctx.line({ jsonrpc: "2.0", id: 2, result: { threadId: "th_1", model: "gpt-x" } });
    expect(ctx.metas).toEqual([{ sessionRef: "th_1" }, { model: "gpt-x" }]);
    expect(ctx.written[3]).toEqual({
      jsonrpc: "2.0",
      id: 3,
      method: "turn/start",
      params: { threadId: "th_1", input: [{ type: "text", text: "hi" }] },
    });
  });

  it("resumes an existing thread when sessionRef is set", () => {
    const ctx = setup({ cwd: "/w", sessionRef: "old-thread" });
    ctx.line({ jsonrpc: "2.0", id: 1, result: {} });
    expect(ctx.lastWritten()).toEqual({ jsonrpc: "2.0", id: 2, method: "thread/resume", params: { threadId: "old-thread" } });
    ctx.line({ jsonrpc: "2.0", id: 2, result: { thread: { id: "old-thread" } } });
    expect(ctx.metas).toEqual([{ sessionRef: "old-thread" }]);
  });

  it("reports handshake failures as error items and closes an active turn", () => {
    const initFail = setup();
    initFail.line({ jsonrpc: "2.0", id: 1, error: { code: -32603, message: "boom" } });
    expect(initFail.types("item-start")[0]).toMatchObject({ itemId: "codex-error-2", kind: "error", status: "failed" });
    expect(initFail.types("item-start")[0]?.text).toContain("initialize 失败：boom");
    expect(initFail.types("turn-end")).toEqual([]);

    const threadFail = setup({ cwd: "/w" });
    threadFail.protocol.prompt({ text: "hi" });
    threadFail.line({ jsonrpc: "2.0", id: 1, result: {} });
    threadFail.line({ jsonrpc: "2.0", id: 2, error: { code: 1, message: "nope" } });
    expect(threadFail.types("item-start")[0]?.text).toContain("会话不可用：nope");
    expect(threadFail.types("turn-end")[0]?.status).toBe("error");
    expect(threadFail.types("turn-end")[0]?.error).toContain("会话不可用");

    const missingId = setup({ cwd: "/w" });
    missingId.line({ jsonrpc: "2.0", id: 1, result: {} });
    missingId.line({ jsonrpc: "2.0", id: 2, result: {} });
    expect(missingId.types("item-start")[0]).toMatchObject({ kind: "error", text: "会话响应缺少 threadId" });
  });
});

describe("codex items and deltas", () => {
  it("streams agent messages and reasoning", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.line({ method: "turn/started", params: { turn: { id: "turn-1" } } });
    ctx.line({ method: "item/started", params: { item: { id: "i1", type: "agentMessage" } } });
    ctx.line({ method: "item/agentMessage/delta", params: { itemId: "i1", delta: "Hel" } });
    ctx.line({ method: "item/agentMessage/delta", params: { itemId: "i1", delta: "lo" } });
    ctx.line({ method: "item/completed", params: { item: { id: "i1", type: "agentMessage", text: "Hello" } } });
    expect(ctx.types("item-start")).toEqual([{ type: "item-start", itemId: "i1", kind: "assistant" }]);
    expect(ctx.deltas).toEqual([
      { itemId: "i1", field: "text", delta: "Hel" },
      { itemId: "i1", field: "text", delta: "lo" },
    ]);
    expect(ctx.types("item-final")).toEqual([{ type: "item-final", itemId: "i1", patch: { text: "Hello" } }]);

    ctx.line({ method: "item/started", params: { item: { id: "r1", type: "reasoning" } } });
    ctx.line({ method: "item/reasoning/summaryTextDelta", params: { itemId: "r1", delta: "think" } });
    ctx.line({ method: "item/completed", params: { item: { id: "r1", type: "reasoning", summary: [{ text: "thought" }] } } });
    expect(ctx.types("item-start")[1]).toEqual({ type: "item-start", itemId: "r1", kind: "reasoning" });
    expect(ctx.types("item-final")[1]).toEqual({ type: "item-final", itemId: "r1", patch: { text: "thought" } });
  });

  it("starts and completes tool items with output and exit code", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.line({ method: "item/started", params: { item: { id: "c1", type: "commandExecution", command: "echo hi" } } });
    ctx.line({ method: "item/commandExecution/outputDelta", params: { itemId: "c1", delta: "hi\n" } });
    ctx.line({
      method: "item/completed",
      params: { item: { id: "c1", type: "commandExecution", status: "completed", aggregatedOutput: "hi\n", exitCode: 0 } },
    });
    expect(ctx.types("item-start")[0]).toEqual({
      type: "item-start",
      itemId: "c1",
      kind: "tool",
      toolName: "commandExecution",
      title: "echo hi",
      status: "running",
      input: "echo hi",
    });
    expect(ctx.deltas).toEqual([{ itemId: "c1", field: "output", delta: "hi\n" }]);
    expect(ctx.types("item-final")[0]).toEqual({
      type: "item-final",
      itemId: "c1",
      patch: { status: "done", output: "hi\n", exitCode: 0 },
    });

    ctx.line({ method: "item/started", params: { item: { id: "c2", type: "commandExecution", command: "false" } } });
    ctx.line({ method: "item/completed", params: { item: { id: "c2", type: "commandExecution", status: "failed", exitCode: 1 } } });
    expect(ctx.types("item-final")[1]).toMatchObject({ itemId: "c2", patch: { status: "failed", output: "", exitCode: 1 } });

    ctx.line({ method: "item/started", params: { item: { id: "m1", type: "mcpToolCall", server: "srv", tool: "tool", arguments: { a: 1 } } } });
    ctx.line({ method: "item/completed", params: { item: { id: "m1", type: "mcpToolCall", result: { ok: true } } } });
    expect(ctx.types("item-start")[2]).toMatchObject({ itemId: "m1", toolName: "mcpToolCall", title: "srv.tool", input: '{"a":1}' });
    expect(ctx.types("item-final")[2]).toEqual({
      type: "item-final",
      itemId: "m1",
      patch: { status: "done", output: '{"ok":true}' },
    });

    ctx.line({ method: "item/started", params: { item: { id: "f1", type: "fileChange", changes: [{ path: "a" }] } } });
    ctx.line({ method: "item/completed", params: { item: { id: "f1", type: "fileChange", status: "completed", changes: [{ path: "a" }] } } });
    expect(ctx.types("item-final")[3]).toEqual({
      type: "item-final",
      itemId: "f1",
      patch: { status: "done", output: '[{"path":"a"}]' },
    });

    ctx.line({ method: "item/started", params: { item: { id: "w1", type: "webSearch", query: "q" } } });
    expect(ctx.types("item-start")[4]).toMatchObject({ itemId: "w1", title: "q", input: "q" });
  });

  it("completes known tool items even without item/started", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.line({ method: "item/completed", params: { item: { id: "c9", type: "commandExecution", status: "completed", aggregatedOutput: "ok" } } });
    expect(ctx.types("item-start")[0]).toMatchObject({ itemId: "c9", kind: "tool", toolName: "commandExecution", title: "command" });
    expect(ctx.types("item-final")[0]).toMatchObject({ itemId: "c9", patch: { status: "done", output: "ok" } });
    ctx.line({ method: "item/completed", params: { item: { id: "u1", type: "userMessage" } } });
    expect(ctx.types("item-start")).toHaveLength(1);
  });
});

describe("codex server requests", () => {
  it("raises approval cards and answers with the decision", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.protocol.prompt({ text: "go" });
    ctx.line({
      jsonrpc: "2.0",
      id: 100,
      method: "item/commandExecution/requestApproval",
      params: { command: "rm -rf /tmp/x", reason: "cleanup" },
    });
    expect(ctx.types("item-start")[0]).toEqual({
      type: "item-start",
      itemId: "codex-approval-100",
      kind: "approval",
      requestId: "100",
      title: "命令执行审批",
      options: APPROVAL_OPTIONS,
      status: "pending",
      detail: "cleanup",
    });
    expect(ctx.protocol.respond("100", { optionId: "acceptForSession" })).toEqual({ ok: true });
    expect(ctx.lastWritten()).toEqual({ jsonrpc: "2.0", id: 100, result: { decision: "acceptForSession" } });
    expect(ctx.types("item-final")[0]).toEqual({
      type: "item-final",
      itemId: "codex-approval-100",
      patch: { status: "resolved", decision: { optionId: "acceptForSession", label: "本会话内允许" } },
    });
    expect(ctx.protocol.respond("100", { optionId: "accept" })).toEqual({ ok: false, error: "未知或已处理的请求" });

    ctx.line({ jsonrpc: "2.0", id: 101, method: "item/fileChange/requestApproval", params: { itemId: "f1" } });
    ctx.line({ jsonrpc: "2.0", id: 102, method: "item/permissions/requestApproval", params: { permissions: ["fs"] } });
    expect(ctx.types("item-start")[1]?.title).toBe("文件修改审批");
    expect(ctx.types("item-start")[2]?.title).toBe("权限审批");
    expect(ctx.protocol.respond("101", { optionId: "bogus" })).toEqual({ ok: false, error: "无效的审批选项" });
    expect(ctx.protocol.respond("999", { optionId: "accept" })).toEqual({ ok: false, error: "未知或已处理的请求" });
  });

  it("normalizes question requests and validates answers", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.line({
      jsonrpc: "2.0",
      id: 200,
      method: "item/tool/requestUserInput",
      params: {
        questions: [
          { id: "q1", question: "选哪个?", header: "选择", options: [{ label: "A", description: "第一" }, { label: "B" }] },
          { id: "q2", question: "另一个问题" },
        ],
      },
    });
    expect(ctx.types("item-start")[0]).toEqual({
      type: "item-start",
      itemId: "codex-question-200",
      kind: "question",
      requestId: "200",
      questions: [
        { id: "q1", question: "选哪个?", header: "选择", options: [{ label: "A", description: "第一" }, { label: "B" }] },
        { id: "q2", question: "另一个问题" },
      ],
      status: "pending",
    });
    expect(ctx.protocol.respond("200", { answers: { q1: "A" } })).toEqual({
      ok: false,
      error: "回答须覆盖全部问题，值为文本或文本数组",
    });
    expect(ctx.protocol.respond("200", { answers: { q1: ["A"], q2: "自由文本" } })).toEqual({ ok: true });
    expect(ctx.lastWritten()).toEqual({
      jsonrpc: "2.0",
      id: 200,
      result: { answers: { q1: { answers: ["A"] }, q2: { answers: ["自由文本"] } } },
    });
    expect(ctx.types("item-final")[0]).toEqual({
      type: "item-final",
      itemId: "codex-question-200",
      patch: { status: "answered", answers: { q1: { answers: ["A"] }, q2: { answers: ["自由文本"] } } },
    });
    ctx.line({ jsonrpc: "2.0", id: 201, method: "item/tool/requestUserInput", params: { questions: [{ question: "无 id" }] } });
    expect(ctx.types("item-start")[1]?.questions).toEqual([{ id: "q0", question: "无 id" }]);
  });

  it("rejects unknown server requests", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.line({ jsonrpc: "2.0", id: 300, method: "x/y" });
    expect(ctx.lastWritten()).toEqual({ jsonrpc: "2.0", id: 300, error: { code: -32601, message: "method not supported" } });
  });
});

describe("codex turn lifecycle", () => {
  it("completes turns with ok, cancelled and error statuses", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.protocol.prompt({ text: "one" });
    ctx.line({ method: "turn/completed", params: { turn: { status: "completed" } } });
    expect(ctx.types("turn-end")).toEqual([{ type: "turn-end", status: "ok" }]);

    ctx.protocol.prompt({ text: "two" });
    ctx.protocol.cancel();
    const interrupt = ctx.written.filter((message) => message.method === "turn/interrupt");
    expect(interrupt).toHaveLength(1);
    expect(interrupt[0]?.params).toEqual({ threadId: "th_1" });
    ctx.protocol.cancel();
    expect(ctx.written.filter((message) => message.method === "turn/interrupt")).toHaveLength(1);
    ctx.line({ method: "turn/completed", params: { turn: { status: "interrupted" } } });
    expect(ctx.types("turn-end")[1]).toEqual({ type: "turn-end", status: "cancelled" });

    ctx.protocol.prompt({ text: "three" });
    ctx.line({ method: "turn/completed", params: { turn: { status: "failed", error: { message: "boom" } } } });
    expect(ctx.types("turn-end")[2]).toEqual({ type: "turn-end", status: "error", error: "boom" });
  });

  it("attaches turn usage to turn-end when present", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.protocol.prompt({ text: "one" });
    ctx.line({ method: "turn/completed", params: { turn: { status: "completed", usage: { input_tokens: 12, output_tokens: 34 } } } });
    expect(ctx.types("turn-end")).toEqual([{ type: "turn-end", status: "ok", usage: { inputTokens: 12, outputTokens: 34 } }]);
    ctx.protocol.prompt({ text: "two" });
    ctx.line({ method: "turn/completed", params: { turn: { status: "completed", usage: { input_tokens: -5 } } } });
    expect(ctx.types("turn-end")[1]).toEqual({ type: "turn-end", status: "ok" });
  });

  it("closes open items and cancels pending approvals on turn end", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.protocol.prompt({ text: "one" });
    ctx.line({ method: "item/started", params: { item: { id: "c1", type: "commandExecution", command: "sleep 9" } } });
    ctx.line({ method: "item/started", params: { item: { id: "a1", type: "agentMessage" } } });
    ctx.line({ jsonrpc: "2.0", id: 100, method: "item/commandExecution/requestApproval", params: { command: "ls" } });
    ctx.line({ method: "turn/completed", params: { turn: { status: "completed" } } });
    const finals = ctx.types("item-final");
    expect(finals).toContainEqual({ type: "item-final", itemId: "c1", patch: { status: "interrupted" } });
    expect(finals).toContainEqual({ type: "item-final", itemId: "a1", patch: { text: "" } });
    expect(finals).toContainEqual({ type: "item-final", itemId: "codex-approval-100", patch: { status: "cancelled" } });
    expect(ctx.types("turn-end")).toEqual([{ type: "turn-end", status: "ok" }]);
  });

  it("reports a failed turn/start response as a turn error", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.protocol.prompt({ text: "one" });
    const turnRequest = ctx.written[ctx.written.length - 1];
    expect(turnRequest?.method).toBe("turn/start");
    ctx.line({ jsonrpc: "2.0", id: turnRequest?.id, error: { code: 1, message: "bad" } });
    expect(ctx.types("turn-end")).toEqual([{ type: "turn-end", status: "error", error: "发送消息失败：bad (code=1)" }]);
  });

  it("tolerates invalid lines and unknown notifications", () => {
    const ctx = setup().ready({ cwd: "/w" });
    ctx.protocol.handleLine("not json");
    ctx.protocol.handleLine("[]");
    ctx.line({ method: "mystery/event", params: {} });
    ctx.line({ method: "item/agentMessage/delta", params: { itemId: "", delta: "x" } });
    ctx.line({ method: "item/started", params: { item: { type: "agentMessage" } } });
    expect(ctx.events).toEqual([]);
    expect(ctx.deltas).toEqual([]);
  });
});
