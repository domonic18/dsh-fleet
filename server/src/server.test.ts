import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { request as httpRequest } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { IncomingHttpHeaders } from "node:http";
import { afterEach, describe, expect, it, vi } from "vitest";
import { AttachmentError } from "./agents/attachments.js";
import type { AgentsService } from "./agents/service.js";
import { createFleetServer, listen } from "./server.js";
import { PACKAGE_VERSION } from "./shared/version.js";

const servers: ReturnType<typeof createFleetServer>[] = [];

async function start() {
  const server = createFleetServer();
  servers.push(server);
  const base = await listen(server);
  return { server, base };
}

function raw(
  base: URL,
  method: string,
  path: string,
  headers: Record<string, string> = {},
): Promise<{ status: number; headers: IncomingHttpHeaders; text: string }> {
  return new Promise((resolve, reject) => {
    const request = httpRequest({ hostname: "127.0.0.1", port: base.port, method, path, headers }, (response) => {
      let text = "";
      response.setEncoding("utf8");
      response.on("data", (chunk: string) => {
        text += chunk;
      });
      response.on("end", () => {
        resolve({ status: response.statusCode ?? 0, headers: response.headers, text });
      });
    });
    request.on("error", reject);
    request.end();
  });
}

afterEach(async () => {
  await Promise.all(servers.splice(0).map((server) => new Promise((resolve) => server.close(() => resolve(null)))));
});

describe("fleet server", () => {
  it("answers /api/healthz with ok and the package version", async () => {
    const { base } = await start();
    const response = await fetch(new URL("/api/healthz", base));
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(await response.json()).toMatchObject({ ok: true, version: PACKAGE_VERSION });
  });

  it("runner 模式：healthz 免令牌，其余 API 不带正确令牌一律 401", async () => {
    const server = createFleetServer({ token: "s3cret-token" });
    servers.push(server);
    const base = await listen(server);
    expect((await fetch(new URL("/api/healthz", base))).status).toBe(200);
    expect((await fetch(new URL("/api/agents/state", base))).status).toBe(401);
    expect((await fetch(new URL("/api/agents/state", base), { headers: { "x-fleet-token": "wrong" } })).status).toBe(401);
    // 没启用 Agent 服务时 401 先于 503：令牌不对连「服务有没有开」都不该知道
    expect((await fetch(new URL("/api/devices/state", base), { headers: { "x-fleet-token": "s3cret-token" } })).status).toBe(503);
  });

  it("开启 token 时：静态资源不带令牌可访问，API 一律拦且响应不带 CORS 头", async () => {
    const dir = mkdtempSync(join(tmpdir(), "fleet-static-"));
    writeFileSync(join(dir, "index.html"), "<html>ok</html>");
    const server = createFleetServer({ token: "s3cret-token", staticDir: dir });
    servers.push(server);
    const base = await listen(server);
    try {
      expect(await (await fetch(new URL("/", base))).text()).toContain("<html>ok</html>");
      const denied = await fetch(new URL("/api/im/channels", base));
      expect(denied.status).toBe(401);
      expect(denied.headers.get("access-control-allow-origin")).toBeNull();
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it("业务层抛的 StatusError 在出口按它的状态码落成响应，其它异常落成 500", async () => {
    const logged = vi.spyOn(console, "error").mockImplementation(() => {});
    const failing = (error: Error): AgentsService =>
      ({
        state: () => {
          throw error;
        },
      }) as unknown as AgentsService;
    try {
      const first = createFleetServer({ agents: failing(new AttachmentError(413, "附件过大")) });
      servers.push(first);
      const rejected = await fetch(new URL("/api/agents/state", await listen(first)));
      expect(rejected.status).toBe(413);
      expect(await rejected.json()).toEqual({ ok: false, error: "附件过大" });

      const second = createFleetServer({ agents: failing(new Error("磁盘炸了")) });
      servers.push(second);
      const internal = await fetch(new URL("/api/agents/state", await listen(second)));
      expect(internal.status).toBe(500);
      expect(await internal.json()).toEqual({ ok: false, error: "服务器内部错误" });
      expect(logged).toHaveBeenCalledTimes(1);
    } finally {
      logged.mockRestore();
    }
  });

  it("rejects unknown api paths with 404 JSON", async () => {
    const { base } = await start();
    const response = await fetch(new URL("/api/unknown", base));
    expect(response.status).toBe(404);
    expect(await response.json()).toEqual({ ok: false, error: "not found" });
  });

  it("rejects disallowed Host headers with 403", async () => {
    const { base } = await start();
    const evil = await raw(base, "GET", "/api/healthz", { host: "evil.example" });
    expect(evil.status).toBe(403);
    expect(JSON.parse(evil.text)).toEqual({ ok: false, error: "Host 不被允许" });
    const localhost = await raw(base, "GET", "/api/healthz", { host: `localhost:${base.port}` });
    expect(localhost.status).toBe(200);
  });

  it("answers agents and dsh api groups with 503 when not wired", async () => {
    const { base } = await start();
    const agents = await fetch(new URL("/api/agents/state", base));
    expect(agents.status).toBe(503);
    expect(await agents.json()).toEqual({ ok: false, error: "外部 Agent 服务未启用" });
    const dsh = await fetch(new URL("/api/dsh/state", base));
    expect(dsh.status).toBe(503);
    expect(await dsh.json()).toEqual({ ok: false, error: "dsh 引擎未接入" });
  });

  it("serves a build-missing hint and rejects non-GET static methods", async () => {
    const { base } = await start();
    const page = await fetch(new URL("/", base));
    expect(page.status).toBe(200);
    expect(page.headers.get("content-type")).toBe("text/plain; charset=utf-8");
    expect(await page.text()).toContain("make app-build");
    const post = await fetch(new URL("/", base), { method: "POST", body: "{}" });
    expect(post.status).toBe(404);
  });
});
