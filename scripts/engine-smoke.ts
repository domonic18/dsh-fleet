import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { request } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DshClient, type FollowValue } from "../server/src/dsh-client/client.js";
import { Engine } from "../server/src/engine/engine.js";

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

async function nextWithin<T>(iterator: AsyncIterator<T>, ms: number): Promise<IteratorResult<T>> {
  let timer: NodeJS.Timeout | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(`${ms}ms 内未收到下一帧`)), ms);
  });
  try {
    return await Promise.race([iterator.next(), timeout]);
  } finally {
    clearTimeout(timer);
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
