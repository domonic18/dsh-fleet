import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createServer } from "node:http";
import type { Server } from "node:http";
import { createAgentsService } from "../agents/service.js";
import type { AgentsService } from "../agents/service.js";
import { memoryTable } from "../agents/memory-table-fixture.js";
import { ChannelError, createHttpChannel } from "../devices/channel.js";
import type { DeviceChannel } from "../devices/channel.js";
import { fakeTunnel } from "../devices/devices-fixture.js";
import { createDeviceManager } from "../devices/manager.js";
import type { DeviceManager } from "../devices/manager.js";
import { createDeviceRegistry } from "../devices/registry.js";
import type { RemoteState } from "../devices/remote-state.js";
import { scopeId } from "../devices/scoped-id.js";
import type { DeviceView } from "../devices/types.js";
import { StatusError } from "../shared/errors.js";
import { createFleetServer, listen } from "../server.js";
import { sendJson } from "./errors.js";
import { createRemoteProxy } from "./remote-proxy.js";
import { AGENT_ROUTE_REMOTE_POLICY } from "./remote-policy.js";
import { createRouteHandler } from "./route.js";

const fixture = fileURLToPath(new URL("../../../scripts/fixtures/claude-fixture.mjs", import.meta.url));
const root = mkdtempSync(join(tmpdir(), "fleet-proxy-"));
const localRoot = mkdtempSync(join(tmpdir(), "fleet-proxy-local-"));

let remoteService: AgentsService;
let localService: AgentsService;
let devices: DeviceManager;
const servers: Server[] = [];
let remoteBase: URL;
let localBase: URL;

function agentConfig() {
  return [{ id: "fake-approve", kind: "claude-code", label: "Fake Approve", command: process.execPath, args: [fixture, "approve"], models: ["fake-a"] }];
}

beforeAll(async () => {
  process.env.FAKE_CLAUDE_DIR = join(root, "fake");
  mkdirSync(join(root, "fake"), { recursive: true });
  writeFileSync(join(root, "remote-note.md"), "# 远端文件\n");
  remoteService = createAgentsService({ dataDir: join(root, "remote-agents"), configAgents: agentConfig(), cancelGraceMs: 300 });
  remoteBase = await start(createFleetServer({ agents: remoteService }));

  devices = createDeviceManager({
    registry: createDeviceRegistry({ table: memoryTable(), newId: () => "dev-1" }),
    startTunnel: () => fakeTunnel(),
    channelFor: () => createHttpChannel(Number(remoteBase.port)),
    allocatePort: async () => 41000,
  });
  await devices.add({ sshHost: "nas", name: "家里的服务器" });
  await devices.reconnect("dev-1");

  localService = createAgentsService({ dataDir: join(root, "local-agents"), configAgents: agentConfig(), cancelGraceMs: 300 });
  localBase = await start(createFleetServer({ agents: localService, devices }));
}, 30_000);

afterAll(async () => {
  localService.dispose();
  remoteService.dispose();
  await devices.dispose();
  for (const server of servers.splice(0)) {
    server.closeAllConnections();
    await new Promise<void>((resolve) => server.close(() => resolve()));
  }
});

async function start(server: Server): Promise<URL> {
  servers.push(server);
  return listen(server);
}

async function post(base: URL, path: string, body: unknown) {
  const response = await fetch(new URL(path, base), { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
  return { status: response.status, json: (await response.json()) as Record<string, unknown> };
}

async function getJson(base: URL, path: string) {
  const response = await fetch(new URL(path, base));
  return (await response.json()) as Record<string, unknown>;
}

// 读一条本地代理 SSE 到满足条件为止
async function readSseUntil(conversationId: string, predicate: (frame: Record<string, unknown>) => boolean, timeoutMs = 10_000): Promise<Record<string, unknown>[]> {
  const response = await fetch(new URL(`/api/agents/events?conversationId=${encodeURIComponent(conversationId)}`, localBase));
  const reader = response.body!.getReader();
  const decoder = new TextDecoder();
  const frames: Record<string, unknown>[] = [];
  let buffer = "";
  const timer = setTimeout(() => {
    void reader.cancel();
  }, timeoutMs);
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      buffer += decoder.decode(value, { stream: true });
      for (;;) {
        const index = buffer.indexOf("\n\n");
        if (index === -1) break;
        const block = buffer.slice(0, index);
        buffer = buffer.slice(index + 2);
        if (!block.startsWith("data: ")) continue;
        const frame = JSON.parse(block.slice(6)) as Record<string, unknown>;
        frames.push(frame);
        if (predicate(frame)) return frames;
      }
    }
  } finally {
    clearTimeout(timer);
    void reader.cancel().catch(() => undefined);
  }
  return frames;
}

describe("远程聚合代理全回路", () => {
  it("state 合并：远端机器人 / 目录带设备前缀与设备名，本地实体不带前缀", async () => {
    await post(remoteBase, "/api/agents/workspace/add", { path: root });
    await post(localBase, "/api/agents/workspace/add", { path: localRoot });
    const state = await getJson(localBase, "/api/agents/state");
    const workspaces = state.workspaces as { id: string; deviceId?: string; deviceName?: string }[];
    const remote = workspaces.find((workspace) => workspace.deviceId === "dev-1");
    expect(remote).toBeDefined();
    expect(remote!.id).toBe(scopeId("dev-1", remote!.id.split(":")[1]!));
    expect(remote!.deviceName).toBe("家里的服务器");
    expect(workspaces.some((workspace) => workspace.deviceId === undefined)).toBe(true);
    const catalog = state.catalog as { id: string; deviceId?: string }[];
    expect(catalog.find((item) => item.id === "dev-1:fake-approve")?.deviceId).toBe("dev-1");
    expect(catalog.some((item) => item.id === "fake-approve")).toBe(true);
  });

  it("显式 deviceId 建机器人 → 代理建对话 → prompt / 审批 / 快照 / SSE 全回路", async () => {
    const added = await post(localBase, "/api/agents/workspace/add", { path: root, deviceId: "dev-1" });
    expect(added.status).toBe(200);
    const workspace = added.json.workspace as { id: string };
    expect(workspace.id.startsWith("dev-1:")).toBe(true);

    const created = await post(localBase, "/api/agents/conversation/create", { workspaceId: workspace.id, agentId: "dev-1:fake-approve" });
    expect(created.status).toBe(200);
    const conversation = created.json.conversation as { id: string; workspaceId: string; agentId: string };
    expect(conversation.id.startsWith("dev-1:")).toBe(true);
    expect(conversation.workspaceId).toBe(workspace.id);
    // agentId 也带前缀：界面按它精确查目录项，不加就会落到本机同名 Agent 上
    expect(conversation.agentId).toBe("dev-1:fake-approve");
    const merged = await getJson(localBase, "/api/agents/state");
    expect((merged.conversations as { id: string; agentId: string }[]).find((item) => item.id === conversation.id)?.agentId).toBe("dev-1:fake-approve");
    expect((merged.catalog as { id: string; deviceId?: string }[]).find((item) => item.id === "dev-1:fake-approve")?.deviceId).toBe("dev-1");

    expect((await post(localBase, "/api/agents/conversation/prompt", { conversationId: conversation.id, text: "审批一下" })).status).toBe(200);
    const frames = await readSseUntil(conversation.id, (frame) => frame.kind === "event" && (frame.event as { type: string }).type === "item-start");
    const snapshot = frames[0]!;
    expect(snapshot.kind).toBe("snapshot");
    expect((snapshot.conversation as { id: string }).id).toBe(conversation.id);
    await readSseUntil(conversation.id, (frame) => frame.kind === "event" && (frame.event as { type: string; kind?: string }).kind === "approval");
    const responded = await post(localBase, "/api/agents/conversation/respond", { conversationId: conversation.id, requestId: "approval-1", decision: { optionId: "allow" } });
    expect(responded.status).toBe(200);
    await readSseUntil(conversation.id, (frame) => frame.kind === "status" && (frame.conversation as { status: string }).status === "idle");

    const snapshotJson = await getJson(localBase, `/api/agents/conversation?conversationId=${encodeURIComponent(conversation.id)}`);
    expect((snapshotJson.conversation as { id: string }).id).toBe(conversation.id);
    const timeline = snapshotJson.timeline as { entries: { type: string; item?: { kind: string; text?: string } }[] };
    const assistant = timeline.entries.find((entry) => entry.type === "item" && entry.item?.kind === "assistant");
    expect(assistant?.item?.text).toBe("已批准：审批一下");
  }, 30_000);

  it("fs 路径按机器人归属映射到远端；远程目录写操作 400", async () => {
    const tree = await post(localBase, "/api/agents/fs/tree", { path: root });
    expect(tree.status).toBe(200);
    const entries = tree.json.entries as { name: string }[];
    expect(entries.some((entry) => entry.name === "remote-note.md")).toBe(true);
    const read = await post(localBase, "/api/agents/fs/read", { path: join(root, "remote-note.md") });
    expect((read.json.file as { content: string }).content).toBe("# 远端文件\n");
    writeFileSync(join(root, "pixel.png"), Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64"));
    const image = await fetch(new URL(`/api/agents/fs/file?path=${encodeURIComponent(join(root, "pixel.png"))}`, localBase));
    expect(image.status).toBe(200);
    expect(image.headers.get("content-type")).toBe("image/png");
    await image.arrayBuffer();
    const local = await post(localBase, "/api/agents/fs/tree", { path: localRoot });
    expect(local.status).toBe(200);
    expect((await post(localBase, "/api/agents/directory/save", { id: "dev-1:fake-approve", kind: "claude-code", label: "x", command: "x" })).status).toBe(400);
  });

  it("scoped-id 编解码", () => {
    expect(scopeId("dev-1", "abc")).toBe("dev-1:abc");
    expect(scopeId("dev-1", "a-b-c")).toBe("dev-1:a-b-c");
  });

  it("fs/list 显式 deviceId 转发远端；~ 在远端 runner 展开为远端 home", async () => {
    const remoteHome = await post(localBase, "/api/agents/fs/list", { deviceId: "dev-1" });
    expect(remoteHome.status).toBe(200);
    expect(remoteHome.json.path).toBe(homedir());

    const tilde = await post(localBase, "/api/agents/fs/list", { deviceId: "dev-1", path: "~/work/.." });
    expect(tilde.status).toBe(200);
    expect(tilde.json.path).toBe(homedir());

    const local = await post(localBase, "/api/agents/fs/list", { path: "~" });
    expect(local.status).toBe(200);
    expect(local.json.path).toBe(homedir());
  });

  it("文件接口显式归属：路径映射到远端时 localOnly 仍走本机，deviceId 显式走远端", async () => {
    const shared = mkdtempSync(join(tmpdir(), "fleet-proxy-shared-"));
    writeFileSync(join(shared, "marker.txt"), "x");
    await post(remoteBase, "/api/agents/workspace/add", { path: shared });
    await devices.reconnect("dev-1");
    await getJson(localBase, "/api/agents/state"); // 刷新远端快照，路径映射才认得新机器人
    // 未声明归属：路径映射命中远端机器人
    expect((await post(localBase, "/api/agents/fs/tree", { path: shared })).status).toBe(200);

    await devices.disconnect("dev-1");
    expect((await post(localBase, "/api/agents/fs/tree", { path: shared })).status).toBe(409);
    // 本机声明：跳过路径映射，直接回放本地路由
    const local = await post(localBase, "/api/agents/fs/tree", { path: shared, localOnly: true });
    expect(local.status).toBe(200);
    // 显式远端：离线即 409（不回落本机）
    expect((await post(localBase, "/api/agents/fs/tree", { path: shared, deviceId: "dev-1" })).status).toBe(409);
    await devices.reconnect("dev-1");
  });

  it("id 归属不一致一律 400：远端工作区配本机 Agent、两个字段指向不同设备", async () => {
    const workspace = (await post(localBase, "/api/agents/workspace/add", { path: mkdtempSync(join(tmpdir(), "fleet-proxy-mixed-")), deviceId: "dev-1" })).json.workspace as { id: string };
    expect((await post(localBase, "/api/agents/conversation/create", { workspaceId: workspace.id, agentId: "fake-approve" })).status).toBe(400);
    expect((await post(localBase, "/api/agents/conversation/create", { workspaceId: workspace.id, agentId: "dev-2:fake-approve" })).status).toBe(400);
    expect((await post(localBase, "/api/agents/conversation/prompt", { conversationId: "dev-1:c", workspaceId: "dev-2:w", text: "x" })).status).toBe(400);
    expect((await post(localBase, "/api/agents/conversation/prompt", { conversationId: "dev-1:c", text: "x", deviceId: "dev-2" })).status).toBe(400);
  });

  it("工作区路由的 id 带前缀转发到远端；附件的局部 id 不带前缀", async () => {
    const added = await post(localBase, "/api/agents/workspace/add", { path: mkdtempSync(join(tmpdir(), "fleet-proxy-ws-")), deviceId: "dev-1" });
    const workspace = added.json.workspace as { id: string };
    const updated = await post(localBase, "/api/agents/workspace/update", { id: workspace.id, name: "远端改名" });
    expect(updated.status).toBe(200);
    const remoteState = await getJson(remoteBase, "/api/agents/state");
    expect((remoteState.workspaces as { id: string; name: string }[]).find((item) => item.id === workspace.id.split(":")[1])?.name).toBe("远端改名");
    const memory = await fetch(new URL(`/api/agents/workspace/memory?id=${encodeURIComponent(workspace.id)}`, localBase));
    expect(memory.status).toBe(200);
    await memory.arrayBuffer();
    // 附件 id 是设备内局部 id：带前缀的对话 + 不带前缀的附件 id 要能落到远端（本地没有这条对话）
    const removed = await post(localBase, "/api/agents/attachment/remove", { conversationId: "dev-1:no-such-conversation", id: "att-1" });
    expect((removed.json as { error?: string }).error).toBe("附件不存在");
  });

  it("远端 install/status 只读查询正常转发，install/start 仍拒绝", async () => {
    const status = await fetch(new URL("/api/agents/install/status?deviceId=dev-1&agentId=claude-code", localBase));
    expect(status.status).toBe(200);
    expect(((await status.json()) as { running?: boolean }).running).toBe(false);
    const started = await post(localBase, "/api/agents/install/start", { agentId: "claude-code", deviceId: "dev-1" });
    expect(started.status).toBe(400);
    expect(started.json).toMatchObject({ error: "远程 Agent 目录只读" });
  });

  it("标记 entityId 的路由正好是带业务主键 id 的 6 条（改路由名时这里会红）", () => {
    const entityRoutes = Object.entries(AGENT_ROUTE_REMOTE_POLICY).filter(([, r]) => r.entityId === true).map(([key]) => key);
    expect(entityRoutes.sort()).toEqual([
      "GET /api/agents/workspace/memory",
      "POST /api/agents/directory/remove",
      "POST /api/agents/directory/save",
      "POST /api/agents/workspace/memory/write",
      "POST /api/agents/workspace/remove",
      "POST /api/agents/workspace/update",
    ]);
    const keys = Object.keys(AGENT_ROUTE_REMOTE_POLICY);
    expect(keys).toContain("POST /api/agents/attachment/remove");
  });
});

// 通道异常与令牌失效的映射：不经真实远端，直接给代理一个脚本化通道
describe("代理的通道错误映射", () => {
  async function withProxy(channel: Partial<DeviceChannel>, run: (post: (path: string, body: unknown) => Promise<{ status: number; json: Record<string, unknown> }>) => Promise<void>): Promise<string[]> {
    const woke: string[] = [];
    const view: DeviceView = { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z", status: "online" };
    const devices = { get: () => view, channel: () => channel, wake: (id: string) => woke.push(id) } as unknown as DeviceManager;
    const remoteState = { state: async () => ({}), cachedSnapshots: () => [] } as unknown as RemoteState;
    const localRoutes = createRouteHandler([["POST /api/agents/conversation/prompt", async ({ response }) => sendJson(response, 200, { ok: true, local: true })]]);
    const proxy = createRemoteProxy({ devices, remoteState, localRoutes });
    const server = createServer((request, response) => {
      const url = new URL(request.url ?? "/", "http://localhost");
      proxy.handle(request, response, url.pathname, url.searchParams).catch((error: unknown) => {
        const status = error instanceof StatusError ? error.status : 500;
        response.writeHead(status, { "content-type": "application/json" });
        response.end(JSON.stringify({ ok: false, error: error instanceof Error ? error.message : String(error) }));
      });
    });
    servers.push(server);
    const base = await listen(server);
    await run(async (path, body) => {
      const response = await fetch(new URL(path, base), { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
      return { status: response.status, json: (await response.json()) as Record<string, unknown> };
    });
    return woke;
  }

  it("远端 401（runner 重启后令牌已换）：503 并唤醒重连", async () => {
    const woke = await withProxy({ request: async () => ({ status: 401, text: "{}" }) }, async (post) => {
      expect((await post("/api/agents/conversation/prompt", { conversationId: "dev-1:c", text: "x" })).status).toBe(503);
    });
    expect(woke).toEqual(["dev-1"]);
  });

  it("通道连接级失败（runner 空闲退出）：503 并唤醒重连；超时报 502 不唤醒", async () => {
    const woke = await withProxy({ request: async () => { throw new ChannelError("socket hang up", true); } }, async (post) => {
      const result = await post("/api/agents/conversation/prompt", { conversationId: "dev-1:c", text: "x" });
      expect(result.status).toBe(503);
      expect(result.json.error).toContain("正在重连");
    });
    expect(woke).toEqual(["dev-1"]);
    const notWoken = await withProxy({ request: async () => { throw new ChannelError("设备通道请求超时", false); } }, async (post) => {
      expect((await post("/api/agents/conversation/prompt", { conversationId: "dev-1:c", text: "x" })).status).toBe(502);
    });
    expect(notWoken).toEqual([]);
  });

  it("不带前缀的请求原样回放给本地路由", async () => {
    await withProxy({}, async (post) => {
      expect((await post("/api/agents/conversation/prompt", { conversationId: "c", text: "x" })).json).toEqual({ ok: true, local: true });
    });
  });
});
