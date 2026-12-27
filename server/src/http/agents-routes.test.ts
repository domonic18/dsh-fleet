import { tmpdir } from "node:os";
import type { AgentsService } from "../agents/service.js";
import { AGENTS, setup } from "../agents/manager-fixture.js";
import type { SetupCtx } from "../agents/manager-fixture.js";
import type { ConversationRecord, WorkspaceRecord } from "../agents/types.js";
import { afterEach, describe, expect, it } from "vitest";
import { createFleetServer, listen } from "../server.js";
import { json, post, raw, SseReader } from "./testkit.js";

const cleanups: (() => Promise<void>)[] = [];

async function startAgentsServer(): Promise<{ base: URL; ctx: SetupCtx }> {
  const ctx = setup();
  const service: AgentsService = {
    manager: ctx.manager,
    catalog: () => Object.values(AGENTS).map((agent) => agent.item),
    models: async (agentId) => {
      const agent = AGENTS[agentId];
      return agent === undefined ? undefined : (agent.entry.models ?? []).map((id) => ({ id }));
    },
    dataDir: "/tmp/fleet-agents-test",
  };
  const server = createFleetServer({ agents: service });
  cleanups.push(() => new Promise((resolve) => server.close(() => resolve())));
  const base = await listen(server);
  return { base, ctx };
}

async function createConversation(base: URL): Promise<ConversationRecord> {
  const added = json((await post(base, "/api/agents/workspace/add", { path: "/tmp/work" })).text);
  const created = json((await post(base, "/api/agents/conversation/create", { workspaceId: (added.workspace as WorkspaceRecord).id, agentId: "claude-code" })).text);
  return created.conversation as ConversationRecord;
}

afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
});

describe("agents routes", () => {
  it("state 聚合工作区、会话、目录与 home", async () => {
    const { base } = await startAgentsServer();
    const body = json((await raw(base, "GET", "/api/agents/state")).text);
    expect(body.workspaces).toEqual([]);
    expect(body.conversations).toEqual([]);
    expect(body.catalog).toEqual(Object.values(AGENTS).map((agent) => agent.item));
    expect(typeof body.home).toBe("string");
  });

  it("body 守卫：415/坏 JSON/非对象/缺参", async () => {
    const { base } = await startAgentsServer();
    expect((await raw(base, "POST", "/api/agents/workspace/add", { "content-type": "text/plain" }, "x")).status).toBe(415);
    const bad = await post(base, "/api/agents/workspace/add", [1]);
    expect(bad.status).toBe(400);
    expect(json(bad.text).error).toBe("请求体须为 JSON 对象");
    const broken = await raw(base, "POST", "/api/agents/workspace/add", { "content-type": "application/json" }, "{bad");
    expect(json(broken.text).error).toBe("请求体不是合法 JSON");
    const missing = await post(base, "/api/agents/workspace/add", {});
    expect(missing.status).toBe(400);
    expect(json(missing.text).error).toBe("缺少参数：path");
  });

  it("workspace add 幂等、fs/list、remove 未知名 404", async () => {
    const { base } = await startAgentsServer();
    const added = json((await post(base, "/api/agents/workspace/add", { path: "/tmp/work" })).text);
    expect(added.ok).toBe(true);
    expect((added.workspace as WorkspaceRecord).path).toBe("/tmp/work");
    const again = json((await post(base, "/api/agents/workspace/add", { path: "/tmp/work" })).text);
    expect(again.existing).toBe(true);
    const listing = json((await post(base, "/api/agents/fs/list", { path: tmpdir() })).text);
    expect(listing.ok).toBe(true);
    expect(Array.isArray(listing.dirs)).toBe(true);
    const badListing = await post(base, "/api/agents/fs/list", { path: "relative/path" });
    expect(badListing.status).toBe(400);
    const removed = await post(base, "/api/agents/workspace/remove", { id: "id-none" });
    expect(removed.status).toBe(404);
    expect(json(removed.text).error).toBe("工作区不存在");
  });

  it("conversation create/configure/rename/delete 回路", async () => {
    const { base } = await startAgentsServer();
    const badCreate = await post(base, "/api/agents/conversation/create", { workspaceId: "id-none", agentId: "claude-code" });
    expect(badCreate.status).toBe(404);
    const workspace = json((await post(base, "/api/agents/workspace/add", { path: "/tmp/work" })).text).workspace as WorkspaceRecord;
    const created = json((await post(base, "/api/agents/conversation/create", { workspaceId: workspace.id, agentId: "claude-code", model: "opus" })).text);
    const conversation = created.conversation as ConversationRecord;
    expect(created.ok).toBe(true);
    expect(conversation.model).toBe("opus");
    const configured = json((await post(base, "/api/agents/conversation/configure", { conversationId: conversation.id, model: "" })).text);
    expect(configured.ok).toBe(true);
    expect((configured.conversation as ConversationRecord).model).toBeUndefined();
    const renamed = json((await post(base, "/api/agents/conversation/rename", { conversationId: conversation.id, title: "新标题" })).text);
    expect((renamed.conversation as ConversationRecord).title).toBe("新标题");
    expect(json((await post(base, "/api/agents/conversation/delete", { conversationId: conversation.id })).text).ok).toBe(true);
    expect((await raw(base, "GET", `/api/agents/conversation?conversationId=${conversation.id}`)).status).toBe(404);
  });

  it("conversation pin 与 workspace update 端点", async () => {
    const { base } = await startAgentsServer();
    const conversation = await createConversation(base);
    const pinned = json((await post(base, "/api/agents/conversation/pin", { conversationId: conversation.id, pinned: true })).text);
    expect((pinned.conversation as ConversationRecord).pinned).toBe(true);
    const unpinned = json((await post(base, "/api/agents/conversation/pin", { conversationId: conversation.id, pinned: false })).text);
    expect(unpinned.conversation).not.toHaveProperty("pinned");
    const badPin = await post(base, "/api/agents/conversation/pin", { conversationId: conversation.id, pinned: "yes" });
    expect(badPin.status).toBe(400);
    expect(json(badPin.text).error).toBe("参数须为布尔：pinned");
    expect((await post(base, "/api/agents/conversation/pin", { conversationId: "nope", pinned: true })).status).toBe(404);

    const workspace = json((await post(base, "/api/agents/workspace/add", { path: "/tmp/work" })).text).workspace as WorkspaceRecord;
    const updated = json(
      (await post(base, "/api/agents/workspace/update", { id: workspace.id, name: " 重命名 ", pinned: true, group: "fleet" })).text,
    );
    expect(updated.ok).toBe(true);
    expect(updated.workspace).toMatchObject({ name: "重命名", pinned: true, group: "fleet" });
    const cleared = json((await post(base, "/api/agents/workspace/update", { id: workspace.id, pinned: false, group: "" })).text);
    expect(cleared.workspace).not.toHaveProperty("pinned");
    expect(cleared.workspace).not.toHaveProperty("group");
    expect((await post(base, "/api/agents/workspace/update", { id: "nope", pinned: true })).status).toBe(404);
    const badField = await post(base, "/api/agents/workspace/update", { id: workspace.id, pinned: 1 });
    expect(badField.status).toBe(400);
    expect(json(badField.text).error).toBe("参数须为布尔：pinned");
  });

  it("models 端点返回静态目录并对未知 Agent 404", async () => {
    const { base } = await startAgentsServer();
    const models = json((await post(base, "/api/agents/models", { agentId: "claude-code" })).text);
    expect(models).toEqual({ ok: true, models: [] });
    expect((await post(base, "/api/agents/models", { agentId: "nope" })).status).toBe(404);
    expect((await post(base, "/api/agents/models", {})).status).toBe(400);
  });

  it("prompt/respond/cancel 驱动 fake driver", async () => {
    const { base, ctx } = await startAgentsServer();
    const conversation = await createConversation(base);
    const empty = await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "" });
    expect(empty.status).toBe(400);
    expect(json(empty.text).error).toBe("缺少参数：text");
    expect(json((await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "你好" })).text).ok).toBe(true);
    expect(ctx.calls.length).toBe(1);
    expect(ctx.calls[0]?.driver.protocol.prompts).toEqual(["你好"]);
    const conflict = await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "再来" });
    expect(conflict.status).toBe(409);
    const responded = json((await post(base, "/api/agents/conversation/respond", { conversationId: conversation.id, requestId: 7, decision: { optionId: "allow" } })).text);
    expect(responded.ok).toBe(true);
    expect(ctx.calls[0]?.driver.protocol.responses).toEqual([{ id: "7", decision: { optionId: "allow" } }]);
    expect(json((await post(base, "/api/agents/conversation/cancel", { conversationId: conversation.id })).text).ok).toBe(true);
    expect(ctx.calls[0]?.driver.protocol.cancels).toBe(1);
    const badDecision = await post(base, "/api/agents/conversation/respond", { conversationId: conversation.id, requestId: "1", decision: [] });
    expect(badDecision.status).toBe(400);
  });

  it("GET conversation 快照与 404/400", async () => {
    const { base } = await startAgentsServer();
    const conversation = await createConversation(base);
    expect((await raw(base, "GET", "/api/agents/conversation")).status).toBe(400);
    expect((await raw(base, "GET", "/api/agents/conversation?conversationId=id-none")).status).toBe(404);
    const snapshot = json((await raw(base, "GET", `/api/agents/conversation?conversationId=${conversation.id}`)).text);
    expect(snapshot.lastSeq).toBe(0);
    expect(snapshot.events).toEqual([]);
    expect(snapshot.timeline).toEqual({ entries: [], turn: "idle" });
    expect((snapshot.conversation as ConversationRecord).id).toBe(conversation.id);
  });

  it("SSE 握手先发 snapshot，prompt 后帧序 status→user-message→turn-start", async () => {
    const { base } = await startAgentsServer();
    expect((await raw(base, "GET", "/api/agents/events")).status).toBe(400);
    const missing = await raw(base, "GET", "/api/agents/events?conversationId=id-none");
    expect(missing.status).toBe(404);
    const conversation = await createConversation(base);
    const abort = new AbortController();
    const sse = await SseReader.open(base, `/api/agents/events?conversationId=${encodeURIComponent(conversation.id)}`, abort.signal);
    const snapshotFrame = await sse.waitFor((frame) => frame.kind === "snapshot");
    expect(snapshotFrame.lastSeq).toBe(0);
    expect((snapshotFrame.conversation as ConversationRecord).id).toBe(conversation.id);
    expect(json((await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "流式" })).text).ok).toBe(true);
    await sse.waitFor((frame) => frame.kind === "event" && (frame.event as { type: string }).type === "turn-start");
    const kinds = sse.all().map((frame) => (frame.kind === "event" ? `event:${(frame.event as { type: string }).type}` : String(frame.kind)));
    expect(kinds).toEqual(["snapshot", "status", "event:user-message", "event:turn-start"]);
    const events = sse.all().filter((frame) => frame.kind === "event");
    expect(events.map((frame) => frame.seq)).toEqual([1, 2]);
    abort.abort();
  });
});
