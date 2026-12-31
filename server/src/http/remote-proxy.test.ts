import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { Server } from "node:http";
import { createAgentsService } from "../agents/service.js";
import type { AgentsService } from "../agents/service.js";
import { memoryTable } from "../agents/memory-table-fixture.js";
import { createHttpChannel } from "../devices/channel.js";
import { fakeTunnel } from "../devices/devices-fixture.js";
import { createDeviceManager } from "../devices/manager.js";
import type { DeviceManager } from "../devices/manager.js";
import { createDeviceRegistry } from "../devices/registry.js";
import { scopeId } from "../devices/scoped-id.js";
import { createFleetServer, listen } from "../server.js";

const fixture = fileURLToPath(new URL("../../../scripts/fixtures/fake-claude.mjs", import.meta.url));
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
    const catalog = state.catalog as { id: string }[];
    expect(catalog.some((item) => item.id === "dev-1:fake-approve")).toBe(true);
    expect(catalog.some((item) => item.id === "fake-approve")).toBe(true);
  });

  it("显式 deviceId 建机器人 → 代理建对话 → prompt / 审批 / 快照 / SSE 全回路", async () => {
    const added = await post(localBase, "/api/agents/workspace/add", { path: root, deviceId: "dev-1" });
    expect(added.status).toBe(200);
    const workspace = added.json.workspace as { id: string };
    expect(workspace.id.startsWith("dev-1:")).toBe(true);

    const created = await post(localBase, "/api/agents/conversation/create", { workspaceId: workspace.id, agentId: "dev-1:fake-approve" });
    expect(created.status).toBe(200);
    const conversation = created.json.conversation as { id: string; workspaceId: string };
    expect(conversation.id.startsWith("dev-1:")).toBe(true);
    expect(conversation.workspaceId).toBe(workspace.id);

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
});
