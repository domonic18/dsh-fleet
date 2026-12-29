import { describe, expect, it } from "vitest";
import { setup } from "./codex-fixture.js";
import { codexThreadParams } from "./codex-app-server.js";

describe("codex reasoning effort", () => {
  it("carries reasoning effort in thread config", () => {
    expect(codexThreadParams({ cwd: "/w", effort: "high" })).toEqual({
      cwd: "/w",
      approvalPolicy: "on-request",
      sandbox: "workspace-write",
      config: { model_reasoning_effort: "high" },
    });
    expect(codexThreadParams({ cwd: "/w", effort: "" })).not.toHaveProperty("config");
  });

  it("sends reasoning effort with thread/start and retries without it on failure", () => {
    const ctx = setup({ cwd: "/w", effort: "high" });
    ctx.line({ jsonrpc: "2.0", id: 1, result: {} });
    expect(ctx.written[2]).toEqual({
      jsonrpc: "2.0",
      id: 2,
      method: "thread/start",
      params: { cwd: "/w", approvalPolicy: "on-request", sandbox: "workspace-write", config: { model_reasoning_effort: "high" } },
    });
    ctx.line({ jsonrpc: "2.0", id: 2, error: { code: 1, message: "unknown config" } });
    expect(ctx.lastWritten()).toEqual({
      jsonrpc: "2.0",
      id: 3,
      method: "thread/start",
      params: { cwd: "/w", approvalPolicy: "on-request", sandbox: "workspace-write" },
    });
    ctx.line({ jsonrpc: "2.0", id: 3, result: { threadId: "th_1" } });
    expect(ctx.metas).toEqual([{ sessionRef: "th_1" }]);
    expect(ctx.types("error")).toEqual([]);
  });

  it("sends reasoning effort with thread/resume and retries without it on failure", () => {
    const ctx = setup({ cwd: "/w", sessionRef: "old-thread", effort: "low" });
    ctx.line({ jsonrpc: "2.0", id: 1, result: {} });
    expect(ctx.lastWritten()).toEqual({
      jsonrpc: "2.0",
      id: 2,
      method: "thread/resume",
      params: { threadId: "old-thread", config: { model_reasoning_effort: "low" } },
    });
    ctx.line({ jsonrpc: "2.0", id: 2, error: { code: -32602, message: "bad config" } });
    expect(ctx.lastWritten()).toEqual({
      jsonrpc: "2.0",
      id: 3,
      method: "thread/resume",
      params: { threadId: "old-thread" },
    });
    ctx.line({ jsonrpc: "2.0", id: 3, result: { thread: { id: "old-thread" } } });
    expect(ctx.metas).toEqual([{ sessionRef: "old-thread" }]);
  });
});
