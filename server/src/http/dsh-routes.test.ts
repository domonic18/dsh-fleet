import type { EngineState } from "../engine/engine.js";
import { afterEach, describe, expect, it } from "vitest";
import { createDshBridge } from "./dsh-bridge.js";
import type { DshBridge, EngineLike } from "./dsh-bridge.js";
import { startFakeDsh } from "./dsh-fake-server.js";
import type { FakeDsh } from "./dsh-fake-server.js";
import { json, post, raw, SseReader, until } from "./testkit.js";
import { createFleetServer, listen } from "../server.js";

const cleanups: (() => Promise<void>)[] = [];

afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
});

async function startRig(makeBridge: (fake: FakeDsh) => DshBridge): Promise<{ base: URL; fake: FakeDsh; bridge: DshBridge }> {
  const fake = await startFakeDsh();
  cleanups.push(() => fake.close());
  const bridge = makeBridge(fake);
  const server = createFleetServer({ dsh: bridge });
  cleanups.push(async () => {
    bridge.dispose();
    server.closeAllConnections();
    await new Promise((resolve) => server.close(() => resolve(null)));
  });
  const base = await listen(server);
  return { base, fake, bridge };
}

function adopted(fake: FakeDsh): DshBridge {
  return createDshBridge({ endpoint: fake.endpoint });
}

describe("dsh routes", () => {
  it("state 走注册表不触发连接，models/sessions 走引擎并合并注册表", async () => {
    const { base, fake } = await startRig(adopted);
    const state = json((await raw(base, "GET", "/api/dsh/state")).text);
    expect(state.ok).toBe(true);
    expect(state.engine).toBe("ready");
    expect(state.source).toBe("registry");
    expect(fake.connects).toBe(0);
    const models = json((await raw(base, "GET", "/api/dsh/models")).text);
    expect((models.catalog as { default: { model: string } }).default.model).toBe("fake-1");
    expect(fake.connects).toBe(1);
    const created = json((await post(base, "/api/dsh/session/create", { cwd: "/tmp/work" })).text);
    expect(created.session).toEqual({ sessionId: "s-1", cwd: "/tmp/work" });
    const sessions = json((await raw(base, "GET", "/api/dsh/sessions")).text);
    expect(sessions.source).toBe("engine");
    const ids = (sessions.sessions as { sessionId: string }[]).map((session) => session.sessionId);
    expect(ids).toContain("s-engine-1");
    expect(ids).toContain("s-1");
    const stateAfter = json((await raw(base, "GET", "/api/dsh/state")).text);
    expect(stateAfter.source).toBe("engine");
  });

  it("session/list 报错时永久回退注册表", async () => {
    const { base, fake } = await startRig(adopted);
    fake.sessionList = "error";
    await post(base, "/api/dsh/session/create", {});
    const sessions = json((await raw(base, "GET", "/api/dsh/sessions")).text);
    expect(sessions.source).toBe("registry");
    expect(sessions.sessions).toEqual([{ sessionId: "s-1" }]);
    const again = json((await raw(base, "GET", "/api/dsh/sessions")).text);
    expect(again.source).toBe("registry");
    expect(fake.apiCalls.filter((call) => call.method === "session/list").length).toBe(1);
  });

  it("prompt/selectModel/cancel 走信封，空文本与超长 400", async () => {
    const { base, fake } = await startRig(adopted);
    expect((await post(base, "/api/dsh/prompt", { sessionId: "s-x", text: "  " })).status).toBe(400);
    expect((await post(base, "/api/dsh/prompt", { sessionId: "s-x", text: "x".repeat(20_001) })).status).toBe(400);
    expect(json((await post(base, "/api/dsh/prompt", { sessionId: "s-x", text: " 你好 " })).text).ok).toBe(true);
    expect(fake.apiCalls.at(-1)?.args).toEqual({
      request: { requestId: expect.any(String), sessionId: "s-x", mode: "queue", content: [{ type: "text", text: "你好" }] },
    });
    const selected = json((await post(base, "/api/dsh/selectModel", { sessionId: "s-x", provider: "p", model: "m", reasoningEffort: "high" })).text);
    expect(selected.selection).toEqual({ provider: "p", model: "m", reasoningEffort: "high" });
    expect(json((await post(base, "/api/dsh/cancel", { sessionId: "s-x" })).text).ok).toBe(true);
  });

  it("引擎不可达：unary 503，state 永不降级", async () => {
    const bridge = createDshBridge({ endpoint: { port: 1, token: "nope" } });
    const server = createFleetServer({ dsh: bridge });
    cleanups.push(async () => {
      bridge.dispose();
      await new Promise((resolve) => server.close(() => resolve(null)));
    });
    const base = await listen(server);
    const models = await raw(base, "GET", "/api/dsh/models");
    expect(models.status).toBe(503);
    expect(json(models.text).error).toBe("dsh 引擎不可用");
    const state = await raw(base, "GET", "/api/dsh/state");
    expect(state.status).toBe(200);
    expect(json(state.text).source).toBe("registry");
  });

  it("SSE 透传 snapshot/assistant-stream/event，done 关流，断连释放 follow 连接", async () => {
    const { base, fake } = await startRig(adopted);
    expect((await raw(base, "GET", "/api/dsh/events")).status).toBe(400);
    const abort = new AbortController();
    const sse = await SseReader.open(base, "/api/dsh/events?sessionId=s-1", abort.signal);
    const snapshot = await sse.waitFor((frame) => frame.kind === "snapshot");
    expect((snapshot.snapshot as { session: { sessionId: string } }).session.sessionId).toBe("follow-1");
    fake.push(0, { type: "assistant-stream", frame: { type: "chunk", text: "你" } });
    fake.push(0, { type: "event", seq: 7, event: { type: "turn/start", seq: 7, time: 1, data: {} } });
    const streamed = await sse.waitFor((frame) => frame.kind === "assistant-stream");
    expect(streamed.frame).toEqual({ type: "chunk", text: "你" });
    const event = await sse.waitFor((frame) => frame.kind === "event");
    expect(event.seq).toBe(7);
    expect((event.event as { type: string }).type).toBe("turn/start");
    fake.endStream(0);
    await sse.waitEnd();
    abort.abort();
    const abort2 = new AbortController();
    const sse2 = await SseReader.open(base, "/api/dsh/events?sessionId=s-1", abort2.signal);
    await sse2.waitFor((frame) => frame.kind === "snapshot");
    abort2.abort();
    await until(() => fake.followStreams[1]?.socket.destroyed === true, "断连后 follow 连接关闭");
  });

  it("WS 崩溃发 notice 关流，死亡后并发重建只 connect 一次", async () => {
    const { base, fake } = await startRig(adopted);
    const abort = new AbortController();
    const sse = await SseReader.open(base, "/api/dsh/events?sessionId=s-1", abort.signal);
    await sse.waitFor((frame) => frame.kind === "snapshot");
    expect(fake.connects).toBe(1);
    fake.killSockets();
    const notice = await sse.waitFor((frame) => frame.kind === "notice");
    expect(String(notice.text)).toContain("引擎流中断");
    await sse.waitEnd();
    abort.abort();
    const [a, b] = await Promise.all([raw(base, "GET", "/api/dsh/models"), raw(base, "GET", "/api/dsh/models")]);
    expect(a.status).toBe(200);
    expect(b.status).toBe(200);
    expect(fake.connects).toBe(2);
  });

  it("引擎路径：首次启动、401 判死重建、崩溃经 engine.start、dispose 后 503", async () => {
    const fake = await startFakeDsh();
    cleanups.push(() => fake.close());
    const record = { state: "idle" as EngineState, starts: 0 };
    const engine: EngineLike = {
      get state() {
        return record.state;
      },
      start: async () => {
        record.starts += 1;
        record.state = "ready";
        return fake.endpoint;
      },
    };
    const bridge = createDshBridge({ engine });
    const server = createFleetServer({ dsh: bridge });
    cleanups.push(async () => {
      bridge.dispose();
      server.closeAllConnections();
      await new Promise((resolve) => server.close(() => resolve(null)));
    });
    const base = await listen(server);
    expect(json((await raw(base, "GET", "/api/dsh/state")).text).engine).toBe("idle");
    expect(fake.connects).toBe(0);
    expect(json((await raw(base, "GET", "/api/dsh/models")).text).ok).toBe(true);
    expect(record.starts).toBe(1);
    fake.revokeCookies();
    expect((await raw(base, "GET", "/api/dsh/models")).status).toBe(502);
    record.state = "error";
    expect((await raw(base, "GET", "/api/dsh/models")).status).toBe(200);
    expect(record.starts).toBe(2);
    expect(fake.connects).toBe(2);
    bridge.dispose();
    expect((await raw(base, "GET", "/api/dsh/models")).status).toBe(503);
  });
});
