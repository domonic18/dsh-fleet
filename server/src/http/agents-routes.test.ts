import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createAgentsService } from "../agents/service.js";
import type { AgentsService } from "../agents/service.js";
import { AGENTS, setup } from "../agents/manager-fixture.js";
import type { SetupCtx } from "../agents/manager-fixture.js";
import type { AgentEntry, ConversationRecord, WorkspaceRecord } from "../agents/types.js";
import { afterEach, describe, expect, it } from "vitest";
import { createFleetServer, listen } from "../server.js";
import { json, post, raw, SseReader } from "./testkit.js";

const cleanups: (() => Promise<void>)[] = [];

async function startAgentsServer(): Promise<{ base: URL; ctx: SetupCtx; service: AgentsService }> {
  const ctx = setup();
  const root = mkdtempSync(join(tmpdir(), "fleet-routes-"));
  const real = createAgentsService({ dataDir: root, warn: () => {} });
  cleanups.push(async () => {
    real.dispose();
    rmSync(root, { recursive: true, force: true });
  });
  const service: AgentsService = {
    ...real,
    manager: ctx.manager,
    attachments: ctx.attachments,
    catalog: async () => Object.values(AGENTS).map((agent) => agent.item),
    models: async (agentId) => {
      const agent = AGENTS[agentId];
      return agent === undefined ? undefined : (agent.entry.models ?? []).map((id) => ({ id }));
    },
    startInstall: (agentId) => (agentId === "claude-code" ? { ok: true } : { ok: false, error: "该 Agent 不支持在此主机一键安装" }),
    installStatus: (agentId) => ({ agentId, running: false, stage: "idle", lines: [] }),
    dataDir: "/tmp/fleet-agents-test",
  };
  const server = createFleetServer({ agents: service });
  cleanups.push(() => new Promise((resolve) => server.close(() => resolve())));
  const base = await listen(server);
  return { base, ctx, service };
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
  it("state 聚合工作区、会话、目录、home 与数据目录", async () => {
    const { base } = await startAgentsServer();
    const body = json((await raw(base, "GET", "/api/agents/state")).text);
    expect(body.workspaces).toEqual([]);
    expect(body.conversations).toEqual([]);
    expect(body.catalog).toEqual(Object.values(AGENTS).map((agent) => agent.item));
    expect(typeof body.home).toBe("string");
    expect(body.dataDir).toBe("/tmp/fleet-agents-test");
  });

  it("directory：保存 → 目录覆盖 → 删除恢复默认，非法输入 400/404", async () => {
    const { base } = await startAgentsServer();
    const before = json((await raw(base, "GET", "/api/agents/directory")).text);
    expect(before.ok).toBe(true);
    expect(before.userIds).toEqual([]);
    expect(before.builtinIds).toEqual(["claude-code", "codex", "acp-gemini", "acp-opencode"]);
    expect((before.agents as AgentEntry[]).map((agent) => agent.id)).toEqual(before.builtinIds);

    const saved = json(
      (await post(base, "/api/agents/directory/save", { id: "claude-code", label: " 我的 Claude ", command: "claude", defaultModel: "sonnet" })).text,
    );
    expect(saved.ok).toBe(true);
    expect(saved.agent).toEqual({
      id: "claude-code",
      kind: "claude-code",
      label: "我的 Claude",
      command: "claude",
      args: [],
      files: [],
      preset: false,
      defaultModel: "sonnet",
    });
    const added = json((await post(base, "/api/agents/directory/save", { id: "my-acp", kind: "acp", label: "Mine", command: "my-acp" })).text);
    expect(added.ok).toBe(true);
    const after = json((await raw(base, "GET", "/api/agents/directory")).text);
    expect(after.userIds).toEqual(["claude-code", "my-acp"]);
    const claude = (after.agents as AgentEntry[]).find((agent) => agent.id === "claude-code");
    expect(claude).toMatchObject({ label: "我的 Claude", defaultModel: "sonnet", preset: false });
    expect((after.agents as AgentEntry[]).map((agent) => agent.id)).toContain("my-acp");

    const invalid = await post(base, "/api/agents/directory/save", { id: "bad id!", kind: "nope" });
    expect(invalid.status).toBe(400);
    expect(json(invalid.text).error).toBe("id 须为 1-64 位字母、数字、- 或 _；kind 不合法；label 须为 1-100 字符；command 须为 1-500 字符");
    const kindChange = await post(base, "/api/agents/directory/save", { id: "claude-code", kind: "codex", label: "x", command: "codex" });
    expect(kindChange.status).toBe(400);
    expect(json(kindChange.text).error).toBe("已有 Agent 不能更改类型");

    const removed = json((await post(base, "/api/agents/directory/remove", { id: "claude-code" })).text);
    expect(removed.ok).toBe(true);
    const restored = json((await raw(base, "GET", "/api/agents/directory")).text);
    expect(restored.userIds).toEqual(["my-acp"]);
    expect((restored.agents as AgentEntry[]).find((agent) => agent.id === "claude-code")).toMatchObject({ label: "Claude Code" });
    expect((restored.agents as AgentEntry[]).find((agent) => agent.id === "claude-code")?.defaultModel).toBeUndefined();
    const gone = await post(base, "/api/agents/directory/remove", { id: "my-acp" });
    expect(json(gone.text).ok).toBe(true);
    expect((await raw(base, "GET", "/api/agents/directory")).text).not.toContain("my-acp");
    const missing = await post(base, "/api/agents/directory/remove", { id: "nope" });
    expect(missing.status).toBe(404);
    expect(json(missing.text).error).toBe("没有可删除的自定义 Agent");
    expect((await post(base, "/api/agents/directory/remove", {})).status).toBe(400);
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

  it("conversation create/configure/rename/delete/restore 回路", async () => {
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
    expect(json((await raw(base, "GET", "/api/agents/state")).text).conversations).toEqual([]);
    const restored = json((await post(base, "/api/agents/conversation/restore", { conversationId: conversation.id })).text);
    expect(restored.ok).toBe(true);
    expect(restored.conversation).toMatchObject({ id: conversation.id, title: "新标题" });
    expect(restored.conversation).not.toHaveProperty("deletedAt");
    expect((await raw(base, "GET", `/api/agents/conversation?conversationId=${conversation.id}`)).status).toBe(200);
    expect(json((await raw(base, "GET", "/api/agents/state")).text).conversations).toHaveLength(1);
    expect((await post(base, "/api/agents/conversation/restore", { conversationId: "id-none" })).status).toBe(404);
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
    const avatar = json(
      (await post(base, "/api/agents/workspace/update", { id: workspace.id, avatarIcon: "rocket", avatarColor: "#3B82F6" })).text,
    );
    expect(avatar.workspace).toMatchObject({ avatarIcon: "rocket", avatarColor: "#3b82f6" });
    const clearedAvatar = json(
      (await post(base, "/api/agents/workspace/update", { id: workspace.id, avatarIcon: "", avatarColor: "" })).text,
    );
    expect(clearedAvatar.workspace).not.toHaveProperty("avatarIcon");
    expect(clearedAvatar.workspace).not.toHaveProperty("avatarColor");
    expect((await post(base, "/api/agents/workspace/update", { id: workspace.id, avatarColor: "blue" })).status).toBe(400);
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

  it("install start/status 端点：可装 ok、不支持 400、缺参 400", async () => {
    const { base } = await startAgentsServer();
    expect(json((await post(base, "/api/agents/install/start", { agentId: "claude-code" })).text).ok).toBe(true);
    const unsupported = await post(base, "/api/agents/install/start", { agentId: "acp-gemini" });
    expect(unsupported.status).toBe(400);
    expect(json(unsupported.text).error).toBe("该 Agent 不支持在此主机一键安装");
    expect((await post(base, "/api/agents/install/start", {})).status).toBe(400);
    expect(json((await raw(base, "GET", "/api/agents/install/status?agentId=claude-code")).text)).toEqual({ agentId: "claude-code", running: false, stage: "idle", lines: [] });
    expect((await raw(base, "GET", "/api/agents/install/status")).status).toBe(400);
  });

  it("prompt/respond/cancel 驱动 fake driver", async () => {
    const { base, ctx } = await startAgentsServer();
    const conversation = await createConversation(base);
    const empty = await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "" });
    expect(empty.status).toBe(400);
    expect(json(empty.text).error).toBe("消息不能为空");
    expect(json((await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "你好" })).text).ok).toBe(true);
    expect(ctx.calls.length).toBe(1);
    expect(ctx.calls[0]?.driver.protocol.prompts).toEqual(["你好"]);
    const queued = await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "再来" });
    expect(queued.status).toBe(200);
    expect(json(queued.text)).toEqual({ ok: true, queued: true });
    expect(json((await post(base, "/api/agents/conversation/clearQueue", { conversationId: conversation.id })).text)).toEqual({ ok: true, cleared: 1 });
    expect((await post(base, "/api/agents/conversation/clearQueue", {})).status).toBe(400);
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

  it("attachment：上传 → GET 字节一致 → prompt 带 id 只落元数据 → remove → 软删后 404、撤销后恢复", async () => {
    const { base, ctx } = await startAgentsServer();
    const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x01, 0x02, 0x03]);
    const missing = await post(base, "/api/agents/attachment/upload", { conversationId: "id-none", name: "a.png", mimeType: "image/png", data: png.toString("base64") });
    expect(missing.status).toBe(404);
    const conversation = await createConversation(base);
    const uploaded = json((await post(base, "/api/agents/attachment/upload", { conversationId: conversation.id, name: "../shot.png", mimeType: "image/png", data: png.toString("base64") })).text);
    expect(uploaded.ok).toBe(true);
    expect(uploaded.attachment).toMatchObject({ name: "shot.png", kind: "image", mimeType: "image/png", size: png.length });
    const id = (uploaded.attachment as { id: string }).id;

    const fetched = await fetch(new URL(`/api/agents/attachment?conversationId=${encodeURIComponent(conversation.id)}&id=${id}`, base));
    expect(fetched.status).toBe(200);
    expect(fetched.headers.get("content-type")).toBe("image/png");
    expect(fetched.headers.get("x-content-type-options")).toBe("nosniff");
    expect(fetched.headers.get("cache-control")).toBe("no-store");
    expect(Buffer.from(await fetched.arrayBuffer()).equals(png)).toBe(true);
    expect((await fetch(new URL(`/api/agents/attachment?conversationId=${conversation.id}&id=nope`, base))).status).toBe(404);
    expect((await raw(base, "GET", "/api/agents/attachment?id=x")).status).toBe(400);

    const badType = await post(base, "/api/agents/attachment/upload", { conversationId: conversation.id, name: "fake.png", mimeType: "image/png", data: Buffer.from("text").toString("base64") });
    expect(badType.status).toBe(415);
    expect(json(badType.text).error).toBe("图片格式不支持或内容与类型不符");
    const badIds = await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "hi", attachmentIds: "x" });
    expect(badIds.status).toBe(400);
    expect(json(badIds.text).error).toBe("参数须为字符串数组：attachmentIds");

    expect(json((await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "看看", attachmentIds: [id] })).text).ok).toBe(true);
    expect(ctx.calls[0]?.driver.protocol.inputs[0]?.attachments?.[0]?.id).toBe(id);
    const snapshotText = (await raw(base, "GET", `/api/agents/conversation?conversationId=${conversation.id}`)).text;
    expect(snapshotText).toContain(`"attachments":[{"id":"${id}","name":"shot.png","kind":"image"`);
    expect(snapshotText).not.toContain("attachments/");
    expect(snapshotText).not.toContain(png.toString("base64"));
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });

    const staged = json((await post(base, "/api/agents/attachment/upload", { conversationId: conversation.id, name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") })).text).attachment as { id: string };
    expect(json((await post(base, "/api/agents/attachment/remove", { conversationId: conversation.id, id: staged.id })).text).ok).toBe(true);
    expect((await post(base, "/api/agents/attachment/remove", { conversationId: conversation.id, id: staged.id })).status).toBe(404);
    expect(await post(base, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "hi", attachmentIds: [staged.id] })).toMatchObject({ status: 400 });

    expect(json((await post(base, "/api/agents/conversation/delete", { conversationId: conversation.id })).text).ok).toBe(true);
    expect((await fetch(new URL(`/api/agents/attachment?conversationId=${conversation.id}&id=${id}`, base))).status).toBe(404);
    expect(
      (await post(base, "/api/agents/attachment/upload", { conversationId: conversation.id, name: "a.png", mimeType: "image/png", data: png.toString("base64") })).status,
    ).toBe(404);
    expect(json((await post(base, "/api/agents/conversation/restore", { conversationId: conversation.id })).text).ok).toBe(true);
    expect((await fetch(new URL(`/api/agents/attachment?conversationId=${conversation.id}&id=${id}`, base))).status).toBe(200);
    expect(json((await post(base, "/api/agents/conversation/delete", { conversationId: conversation.id })).text).ok).toBe(true);
    expect((await fetch(new URL(`/api/agents/attachment?conversationId=${conversation.id}&id=${id}`, base))).status).toBe(404);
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
    // user-message 落库后先广播带 preview 的 status 帧，再进 turn-start
    expect(kinds).toEqual(["snapshot", "status", "event:user-message", "status", "event:turn-start"]);
    const statusFrames = sse.all().filter((frame) => frame.kind === "status");
    expect((statusFrames[statusFrames.length - 1]?.conversation as ConversationRecord).preview).toBe("流式");
    const events = sse.all().filter((frame) => frame.kind === "event");
    expect(events.map((frame) => frame.seq)).toEqual([1, 2]);
    abort.abort();
  });
});
