import { request as httpRequest } from "node:http";
import type { IncomingHttpHeaders } from "node:http";
import { afterEach, describe, expect, it } from "vitest";
import { createFleetServer, listen } from "./server.js";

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
    expect(await response.json()).toEqual({ ok: true, version: "0.1.0" });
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
