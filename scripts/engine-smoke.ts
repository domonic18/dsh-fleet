import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { request } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";

const DSH_VERSION = (JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8")) as { engines: { dsh: string } }).engines.dsh;
const PROFILE = "fleet-smoke";
const BOOT_TIMEOUT_MS = 60_000;
const TOKEN_URL = /http:\/\/127\.0\.0\.1:\d+\/\?token=[A-Za-z0-9_-]+/;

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

async function bootEngine(env: NodeJS.ProcessEnv): Promise<{ child: ReturnType<typeof spawn>; url: string }> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`引擎 ${BOOT_TIMEOUT_MS}ms 内未打印 token URL`)), BOOT_TIMEOUT_MS);
    const child = spawn("dsh", ["--profile", PROFILE, "--no-open", "--host", "127.0.0.1", "--port", "0"], {
      env,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let buffer = "";
    const collect = (chunk: Buffer) => {
      buffer += chunk.toString("utf8");
      const matched = TOKEN_URL.exec(buffer);
      if (matched) {
        clearTimeout(timer);
        resolve({ child, url: matched[0] });
      }
    };
    child.stdout?.on("data", collect);
    child.stderr?.on("data", collect);
    child.on("error", (error) => {
      clearTimeout(timer);
      reject(error);
    });
    child.on("exit", (code) => {
      clearTimeout(timer);
      reject(new Error(`引擎提前退出（code ${code}）`));
    });
  });
}

function stopEngine(child: ReturnType<typeof spawn>) {
  return new Promise((resolve) => {
    if (child.exitCode !== null) {
      resolve(null);
      return;
    }
    child.once("exit", () => resolve(null));
    child.kill("SIGTERM");
  });
}

async function main() {
  const version = execFileSync("dsh", ["--version"], { encoding: "utf8" }).split("\n")[0]?.trim() ?? "";
  assert(version === DSH_VERSION, `dsh 版本 ${version}（期望 ${DSH_VERSION}）`);

  const home = mkdtempSync(join(tmpdir(), "dsh-fleet-smoke-"));
  const env = { ...process.env, DSH_HOME: home };
  let child: ReturnType<typeof spawn> | undefined;
  try {
    execFileSync("dsh", ["--profile", PROFILE, "--from-default-profile", "web", "--dump-config"], {
      env,
      stdio: "ignore",
    });
    console.log("ok    隔离 profile 就绪（独立 DSH_HOME，不碰 ~/.dsh）");

    const booted = await bootEngine(env);
    child = booted.child;
    const port = Number(new URL(booted.url).port);
    const token = new URL(booted.url).searchParams.get("token") ?? "";
    console.log(`ok    引擎启动并打印 token URL（临时端口 ${port}）`);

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
  } finally {
    if (child !== undefined) await stopEngine(child);
    rmSync(home, { recursive: true, force: true });
  }
  console.log("engine-smoke: 全部断言通过");
}

main().catch((error) => {
  console.error(`engine-smoke: ${error instanceof Error ? error.message : String(error)}`);
  process.exit(1);
});
