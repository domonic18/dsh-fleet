import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { request } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DshClient, type FollowValue } from "../server/src/dsh-client/client.js";
import { Engine } from "../server/src/engine/engine.js";
import { createDshBridge } from "../server/src/http/dsh-bridge.js";
import { createFleetServer, listen } from "../server/src/server.js";

const DSH_VERSION = (JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8")) as { engines: { dsh: string } }).engines.dsh;
const TURN_END_TIMEOUT_MS = 30_000;

interface Probe {
  status: number;
  setCookies: string[];
}

function probe(port: number, path: string, headers: Record<string, string> = {}): Promise<Probe> {
  return new Promise((resolve, reject) => {
    const req = request({ host: "127.0.0.1", port, path, method: "GET", headers }, (res) => {
      res.resume();
      res.on("end", () => resolve({ status: res.statusCode ?? 0, setCookies: res.headers["set-cookie"] ?? [] }));
    });
    req.on("error", reject);
    req.end();
  });
}

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(`断言失败：${message}`);
  console.log(`ok    ${message}`);
}

function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(`${ms}ms 内未收到下一帧`)), ms);
  });
  return Promise.race([promise, timeout]).finally(() => {
    clearTimeout(timer);
  });
}

async function nextWithin<T>(iterator: AsyncIterator<T>, ms: number): Promise<IteratorResult<T>> {
  return withTimeout(iterator.next(), ms);
}

interface HttpResult {
  status: number;
  body: Record<string, unknown>;
}

async function httpCall(base: URL, method: string, path: string, payload?: unknown): Promise<HttpResult> {
  const init: RequestInit = { method };
  if (payload !== undefined) {
    init.headers = { "content-type": "application/json" };
    init.body = JSON.stringify(payload);
  }
  const response = await fetch(new URL(path, base), init);
  return { status: response.status, body: (await response.json()) as Record<string, unknown> };
}

interface SseCursor {
  reader: ReadableStreamDefaultReader<Uint8Array>;
  buffer: string;
  decoder: InstanceType<typeof TextDecoder>;
}

async function nextSseFrame(cursor: SseCursor, ms: number): Promise<Record<string, unknown>> {
  for (;;) {
    const index = cursor.buffer.indexOf("\n\n");
    if (index !== -1) {
      const block = cursor.buffer.slice(0, index);
      cursor.buffer = cursor.buffer.slice(index + 2);
      const line = block.split("\n").find((candidate) => candidate.startsWith("data: "));
      if (line !== undefined) return JSON.parse(line.slice("data: ".length)) as Record<string, unknown>;
      continue;
    }
    const chunk = await withTimeout(cursor.reader.read(), ms);
    if (chunk.done === true) throw new Error("SSE 流提前结束");
    cursor.buffer += cursor.decoder.decode(chunk.value, { stream: true });
  }
}

async function main() {
  const version = execFileSync("dsh", ["--version"], { encoding: "utf8" }).split("\n")[0]?.trim() ?? "";
  assert(version === DSH_VERSION, `dsh 版本 ${version}（期望 ${DSH_VERSION}）`);

  const home = mkdtempSync(join(tmpdir(), "dsh-fleet-smoke-"));
  const engine = new Engine({ dshHome: home });
  let client: DshClient | undefined;
  try {
    const { port, token } = await engine.start();
    console.log(`ok    引擎启动并打印 token URL（临时端口 ${port}，隔离 DSH_HOME）`);

    const exchange = await probe(port, `/?token=${token}`);
    assert(exchange.status === 303, "token 换 cookie 返回 303");
    const cookie = exchange.setCookies[0]?.split(";")[0];
    assert(cookie !== undefined && cookie.length > 0, "换 cookie 响应带 set-cookie");

    const page = await probe(port, "/", { cookie: cookie ?? "" });
    assert(page.status === 200, "带 cookie 访问 / 返回 200");

    const forgedHost = await probe(port, "/", { cookie: cookie ?? "", host: `probe.invalid:${port}` });
    assert(forgedHost.status === 403, "伪造 Host 头被 403（防 DNS-rebinding）");

    const forgedOrigin = await probe(port, "/", { cookie: cookie ?? "", origin: "http://probe.invalid" });
    assert(forgedOrigin.status === 403, "外来 Origin 被 403");

    const badToken = await probe(port, "/?token=invalid-token");
    assert(badToken.status !== 303 && badToken.setCookies.length === 0, "错误 token 不发 cookie");

    client = await DshClient.connect(port, token);
    assert(client.deadReason === undefined, "/connect 换 v2 API cookie 并建立复用 WS");

    const catalog = await client.modelsCatalog();
    const defaultModel = catalog.default?.model ?? "";
    assert(defaultModel.length > 0, `models/catalog 有默认模型（${defaultModel}）`);

    const session = await client.createSession({ cwd: home });
    assert(session.sessionId.length > 0, `session/create 建会话（${session.sessionId}）`);

    const follow = client.follow(session.sessionId);
    const first = (await nextWithin(follow, TURN_END_TIMEOUT_MS)).value as FollowValue;
    assert(first.type === "snapshot", "session/follow 流首帧为 snapshot");

    await client.prompt(session.sessionId, "你好");
    console.log("ok    session/prompt 被接受（隔离 home 无凭据，预期 turn 以 error 收尾）");

    let sawTurnEnd = false;
    for (let i = 0; i < 200 && !sawTurnEnd; i++) {
      const { value, done } = await nextWithin(follow, TURN_END_TIMEOUT_MS);
      if (done === true) break;
      if (value.type === "event" && value.event.type === "turn/end") sawTurnEnd = true;
    }
    assert(sawTurnEnd, "无凭据 turn 以 turn/end 干净收尾（不挂死）");

    await follow.return(undefined);

    // http 桥接段：领养引擎端点建 bridge + 路由 + SSE
    const bridge = createDshBridge({ endpoint: { port, token } });
    const server = createFleetServer({ dsh: bridge });
    const base = await listen(server);
    try {
      const state = await httpCall(base, "GET", "/api/dsh/state");
      assert(state.body.engine === "ready" && state.body.source === "registry", "http state：引擎 ready、未连接时走注册表");
      const models = await httpCall(base, "GET", "/api/dsh/models");
      const httpModel = (models.body.catalog as { default?: { model?: string } }).default?.model ?? "";
      assert(models.status === 200 && httpModel.length > 0, `http models/catalog 默认模型（${httpModel}）`);
      const created = await httpCall(base, "POST", "/api/dsh/session/create", {});
      const httpSession = (created.body.session as { sessionId: string }).sessionId;
      assert(httpSession.length > 0, `http session/create 建会话（${httpSession}）`);

      const abort = new AbortController();
      const events = await fetch(new URL(`/api/dsh/events?sessionId=${encodeURIComponent(httpSession)}`, base), {
        signal: abort.signal,
      });
      const reader = events.body?.getReader();
      if (reader === undefined) throw new Error("http SSE 无响应体");
      const cursor: SseCursor = { reader, buffer: "", decoder: new TextDecoder() };
      const firstFrame = await nextSseFrame(cursor, TURN_END_TIMEOUT_MS);
      assert(firstFrame.kind === "snapshot", "http SSE 首帧 snapshot");

      const prompted = await httpCall(base, "POST", "/api/dsh/prompt", { sessionId: httpSession, text: "你好" });
      assert(prompted.status === 200, "http prompt 被接受");
      let sawHttpTurnEnd = false;
      for (let i = 0; i < 200 && !sawHttpTurnEnd; i++) {
        const frame = await nextSseFrame(cursor, TURN_END_TIMEOUT_MS);
        if (frame.kind === "event" && (frame.event as { type?: string }).type === "turn/end") sawHttpTurnEnd = true;
      }
      assert(sawHttpTurnEnd, "http 无凭据 turn 以 turn/end 干净收尾（不挂死）");

      abort.abort();
      const afterAbort = await httpCall(base, "GET", "/api/dsh/models");
      assert(afterAbort.status === 200, "http 断连后 RPC 仍正常");

      // 会话管理走宿主 session/rename + workspace/*：list 带 title/pinned，归档的会话被过滤、撤销后恢复
      const renamed = await httpCall(base, "POST", "/api/dsh/session/rename", { sessionId: httpSession, title: "冒烟会话" });
      assert(renamed.status === 200 && renamed.body.title === "冒烟会话", "http session/rename 生效");
      assert((await httpCall(base, "POST", "/api/dsh/session/rename", { sessionId: "session-nope", title: "x" })).status === 404, "http rename 不存在 404");
      assert((await httpCall(base, "POST", "/api/dsh/session/pin", { sessionId: httpSession, pinned: true })).status === 200, "http session/pin 受理");
      const listed = await httpCall(base, "GET", "/api/dsh/sessions");
      const listedSession = (listed.body.sessions as { sessionId: string; title?: string; pinned?: boolean }[]).find((item) => item.sessionId === httpSession);
      assert(
        listed.body.source === "engine" && listedSession?.title === "冒烟会话" && listedSession?.pinned === true,
        "http sessions 走引擎 list：带 title 与 pinned",
      );
      assert((await httpCall(base, "POST", "/api/dsh/session/archive", { sessionId: httpSession })).status === 200, "http session/archive 受理");
      const afterArchive = await httpCall(base, "GET", "/api/dsh/sessions");
      assert(
        !(afterArchive.body.sessions as { sessionId: string }[]).some((item) => item.sessionId === httpSession),
        "http 归档后 sessions 不含该会话",
      );
      assert((await httpCall(base, "POST", "/api/dsh/session/unarchive", { sessionId: httpSession })).status === 200, "http session/unarchive 受理");
      const afterRestore = await httpCall(base, "GET", "/api/dsh/sessions");
      assert(
        (afterRestore.body.sessions as { sessionId: string }[]).some((item) => item.sessionId === httpSession),
        "http 撤销归档后 sessions 恢复",
      );
      bridge.dispose();
      const disposed = await httpCall(base, "GET", "/api/dsh/models");
      assert(disposed.status === 503, "http dispose 后 /api/dsh 返回 503");
    } finally {
      bridge.dispose();
      server.closeAllConnections();
      await new Promise((resolve) => server.close(() => resolve(null)));
    }
  } finally {
    client?.close();
    await engine.stop();
    assert(engine.state === "stopped", "引擎停机退出");
    rmSync(home, { recursive: true, force: true });
  }
  console.log("engine-smoke: 全部断言通过");
}

main().catch((error) => {
  console.error(`engine-smoke: ${error instanceof Error ? error.message : String(error)}`);
  process.exit(1);
});
