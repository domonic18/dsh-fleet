import { afterEach, describe, expect, it } from "vitest";
import { createDshBridge } from "./dsh-bridge.js";
import type { DshBridge } from "./dsh-bridge.js";
import { startFakeDsh } from "./dsh-fake-server-fixture.js";
import type { FakeDsh } from "./dsh-fake-server-fixture.js";
import { json, post, raw, SseReader, until } from "./http-fixture.js";
import { createFleetServer, listen } from "../server.js";

const cleanups: (() => Promise<void>)[] = [];

afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
});

async function startRig(): Promise<{ base: URL; fake: FakeDsh; bridge: DshBridge }> {
  const fake = await startFakeDsh();
  cleanups.push(() => fake.close());
  const bridge = createDshBridge({ endpoint: fake.endpoint });
  const server = createFleetServer({ dsh: bridge });
  cleanups.push(async () => {
    bridge.dispose();
    server.closeAllConnections();
    await new Promise((resolve) => server.close(() => resolve(null)));
  });
  const base = await listen(server);
  return { base, fake, bridge };
}

interface McpServerView {
  name: string;
  own: boolean;
  entry: Record<string, unknown>;
}

interface McpStateBody {
  ok: boolean;
  writable: boolean;
  revision: number;
  servers: McpServerView[];
}

function mcpState(base: URL): Promise<McpStateBody> {
  return raw(base, "GET", "/api/dsh/mcp").then((result) => json(result.text) as unknown as McpStateBody);
}

describe("dsh mcp routes", () => {
  it("GET 空状态；save 校验 name/entry 并写 user 层", async () => {
    const { base, fake } = await startRig();
    const initial = await mcpState(base);
    expect(initial).toEqual({ ok: true, writable: true, revision: 0, servers: [] });

    expect((await post(base, "/api/dsh/mcp/save", { name: "bad name", entry: {}, expectedRevision: 0 })).status).toBe(400);
    expect((await post(base, "/api/dsh/mcp/save", { name: "a".repeat(33), entry: {}, expectedRevision: 0 })).status).toBe(400);
    expect((await post(base, "/api/dsh/mcp/save", { name: "x", entry: { transport: "grpc" }, expectedRevision: 0 })).status).toBe(400);
    expect((await post(base, "/api/dsh/mcp/save", { name: "x", entry: { transport: "stdio" }, expectedRevision: 0 })).status).toBe(400);
    const badUrl = await post(base, "/api/dsh/mcp/save", { name: "x", entry: { transport: "streamable-http", url: "ftp://a" }, expectedRevision: 0 });
    expect(badUrl.status).toBe(400);
    expect(json(badUrl.text).error).toBe("URL 须为 http:// 或 https:// 地址");
    expect((await post(base, "/api/dsh/mcp/save", { name: "x", entry: { transport: "stdio", command: "node", args: [1] }, expectedRevision: 0 })).status).toBe(400);
    expect((await post(base, "/api/dsh/mcp/save", { name: "x", entry: { transport: "stdio", command: "node", env: { A: 1 } }, expectedRevision: 0 })).status).toBe(400);
    expect((await post(base, "/api/dsh/mcp/save", { name: "x", entry: { transport: "stdio", command: "node" } })).status).toBe(400);

    const saved = await post(base, "/api/dsh/mcp/save", {
      name: "demo",
      entry: { transport: "stdio", command: " node ", args: ["/tmp/s.mjs"], env: { TOKEN: "t" }, cwd: " /tmp ", url: "http://ignored", enabled: true, toolLoading: "on-demand", startupTimeoutMs: 5000, reconnect: { maxAttempts: 3 }, bogus: 1 },
      expectedRevision: 0,
    });
    expect(saved.status).toBe(200);
    const state = json(saved.text) as unknown as McpStateBody;
    expect(state.revision).toBe(1);
    expect(state.servers).toEqual([
      {
        name: "demo",
        own: true,
        entry: {
          transport: "stdio",
          command: "node",
          args: ["/tmp/s.mjs"],
          env: { TOKEN: "t" },
          cwd: "/tmp",
          enabled: true,
          toolLoading: "on-demand",
          startupTimeoutMs: 5000,
          reconnect: { maxAttempts: 3 },
          url: "",
          headers: {},
        },
      },
    ]);
    const mutate = fake.apiCalls.find((call) => call.method === "settings/mutate");
    expect(mutate?.args).toEqual({
      ns: "mcp-manager",
      expectedRevision: 0,
      ops: [
        {
          op: "set",
          path: ["servers", "demo"],
          value: { transport: "stdio", command: "node", args: ["/tmp/s.mjs"], env: { TOKEN: "t" }, cwd: "/tmp", enabled: true, toolLoading: "on-demand", startupTimeoutMs: 5000, reconnect: { maxAttempts: 3 } },
        },
      ],
    });
  });

  it("http 凭证：oauth 补齐 credentialKey，模板 URL 跳过本地校验", async () => {
    const { base, fake } = await startRig();
    const saved = await post(base, "/api/dsh/mcp/save", {
      name: "remote",
      entry: { transport: "streamable-http", url: "https://example.test/mcp", headers: { "X-Key": "v" }, oauth: { scope: "read" }, enabled: false },
      expectedRevision: 0,
    });
    expect(saved.status).toBe(200);
    const value = (fake.apiCalls.find((call) => call.method === "settings/mutate")?.args as { ops: { value: unknown }[] }).ops[0]?.value;
    expect(value).toEqual({
      transport: "streamable-http",
      url: "https://example.test/mcp",
      headers: { "X-Key": "v" },
      enabled: false,
      oauth: { scope: "read", credentialKey: "mcp-client/remote" },
    });
    const templated = await post(base, "/api/dsh/mcp/save", {
      name: "tpl",
      entry: { transport: "streamable-http", url: "${BASE_URL}/mcp", enabled: true },
      expectedRevision: 1,
    });
    expect(templated.status).toBe(200);
  });

  it("错误映射：陈旧 revision 409、宿主拒绝 400 剥前缀、未知服务器 404", async () => {
    const { base } = await startRig();
    const stale = await post(base, "/api/dsh/mcp/save", {
      name: "demo",
      entry: { transport: "stdio", command: "node" },
      expectedRevision: 9,
    });
    expect(stale.status).toBe(409);
    expect(json(stale.text).error).toBe("配置已被其他窗口修改，请刷新后重试");

    const probeMissing = await post(base, "/api/dsh/mcp/probe", { name: "nope" });
    expect(probeMissing.status).toBe(404);
    expect(json(probeMissing.text).error).toBe("MCP 服务器不存在");
    expect((await post(base, "/api/dsh/mcp/restart", { name: "nope" })).status).toBe(404);
    expect((await post(base, "/api/dsh/mcp/enabled", { name: "nope", enabled: false, expectedRevision: 0 })).status).toBe(404);
    expect((await post(base, "/api/dsh/mcp/delete", { name: "nope", expectedRevision: 0 })).status).toBe(404);
  });

  it("enabled 开关与 delete：读写 user 层并回全量状态", async () => {
    const { base } = await startRig();
    await post(base, "/api/dsh/mcp/save", { name: "demo", entry: { transport: "stdio", command: "node" }, expectedRevision: 0 });
    const toggled = await post(base, "/api/dsh/mcp/enabled", { name: "demo", enabled: false, expectedRevision: 1 });
    expect(toggled.status).toBe(200);
    const state = json(toggled.text) as unknown as McpStateBody;
    expect(state.revision).toBe(2);
    expect(state.servers[0]?.entry.enabled).toBe(false);
    const deleted = await post(base, "/api/dsh/mcp/delete", { name: "demo", expectedRevision: 2 });
    expect(deleted.status).toBe(200);
    expect((json(deleted.text) as unknown as McpStateBody).servers).toEqual([]);
    expect((json(deleted.text) as unknown as McpStateBody).revision).toBe(3);
  });

  it("probe 成功/失败结果透传，restart 走宿主", async () => {
    const { base, fake } = await startRig();
    await post(base, "/api/dsh/mcp/save", { name: "demo", entry: { transport: "stdio", command: "node" }, expectedRevision: 0 });
    const ok = await post(base, "/api/dsh/mcp/probe", { name: "demo" });
    expect(ok.status).toBe(200);
    expect(json(ok.text).probe).toEqual({
      ok: true,
      serverInfo: { name: "fake-mcp", version: "1.0.0" },
      toolNames: ["echo", "ping"],
      truncated: false,
      durationMs: 12,
      closeConfirmed: true,
    });
    fake.mcp.probeResult = { ok: false, stage: "connect", message: "spawn ENOENT", durationMs: 5, closeConfirmed: true };
    expect(json((await post(base, "/api/dsh/mcp/probe", { name: "demo" })).text).probe).toEqual({
      ok: false,
      stage: "connect",
      message: "spawn ENOENT",
      durationMs: 5,
      closeConfirmed: true,
    });
    expect((await post(base, "/api/dsh/mcp/restart", { name: "demo" })).status).toBe(200);
    expect(fake.apiCalls.at(-1)).toEqual({ method: "mcpManager/restart", args: { name: "demo" } });
  });

  it("events：每条 SSE 独立 watch 连接，全量帧按 snapshot 下发，断连关闭连接", async () => {
    const { base, fake } = await startRig();
    const abort = new AbortController();
    const sse = await SseReader.open(base, "/api/dsh/mcp/events", abort.signal);
    const first = await sse.waitFor((frame) => frame.kind === "snapshot");
    expect(first.servers).toEqual([]);
    await post(base, "/api/dsh/mcp/save", { name: "demo", entry: { transport: "stdio", command: "node" }, expectedRevision: 0 });
    const updated = await sse.waitFor((frame) => frame.kind === "snapshot" && (frame.servers as unknown[]).length === 1);
    expect((updated.servers as { name: string; status: { state: string; toolCount?: number } }[])[0]).toMatchObject({
      name: "demo",
      status: { state: "connected", toolCount: 2 },
    });
    fake.mcp.setStatus("demo", { state: "failed", reason: "gave-up", lastError: "boom" });
    const failed = await sse.waitFor(
      (frame) => frame.kind === "snapshot" && (frame.servers as { status: { state: string } }[])[0]?.status.state === "failed",
    );
    expect((failed.servers as { status: { reason: string; lastError: string } }[])[0]?.status).toEqual({
      state: "failed",
      reason: "gave-up",
      lastError: "boom",
    });
    expect(fake.mcp.streams.length).toBe(1);
    abort.abort();
    await until(() => fake.mcp.streams[0]?.socket.destroyed === true, "断连后 watch 连接关闭");
  });

  it("skills：按 sessionId 取技能目录，缺参与未知会话报错", async () => {
    const { base, fake } = await startRig();
    expect((await raw(base, "GET", "/api/dsh/skills")).status).toBe(400);
    const ok = await raw(base, "GET", "/api/dsh/skills?sessionId=s-engine-1");
    expect(ok.status).toBe(200);
    expect(json(ok.text)).toEqual({ ok: true, skills: fake.mcp.skills });
    expect(fake.apiCalls.at(-1)).toEqual({ method: "skills/list", args: { request: { sessionId: "s-engine-1" } } });
    const missing = await raw(base, "GET", "/api/dsh/skills?sessionId=missing");
    expect(missing.status).toBe(404);
    expect(json(missing.text).error).toBe("会话不存在");
  });
});
