import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { request as httpRequest } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { createFleetServer, listen } from "../server.js";

const cleanups: (() => void)[] = [];
const servers: ReturnType<typeof createFleetServer>[] = [];

async function startWithBuild(): Promise<{ base: URL; web: string; root: string }> {
  const root = mkdtempSync(join(tmpdir(), "fleet-static-"));
  cleanups.push(() => rmSync(root, { recursive: true, force: true }));
  const web = join(root, "web");
  mkdirSync(join(web, "assets"), { recursive: true });
  writeFileSync(join(web, "index.html"), "<html>fleet</html>");
  writeFileSync(join(web, "assets", "app.js"), "console.log(1)");
  writeFileSync(join(web, "assets", "core.wasm"), "wasm-bytes");
  writeFileSync(join(web, "flutter_bootstrap.js"), "bootstrap");
  writeFileSync(join(root, "secret.txt"), "outside");
  const server = createFleetServer({ staticDir: web });
  servers.push(server);
  const base = await listen(server);
  return { base, web, root };
}

function raw(base: URL, path: string, method = "GET"): Promise<{ status: number; text: string; type: string | undefined; cache: string | undefined; cors: string | null }> {
  return new Promise((resolve, reject) => {
    const request = httpRequest({ hostname: "127.0.0.1", port: base.port, method, path }, (response) => {
      let text = "";
      let ended = false;
      response.setEncoding("utf8");
      response.on("data", (chunk: string) => {
        text += chunk;
      });
      response.on("close", () => {
        if (!ended) reject(new Error("连接被掐断"));
      });
      response.on("end", () => {
        ended = true;
        resolve({
          status: response.statusCode ?? 0,
          text,
          type: response.headers["content-type"],
          cache: response.headers["cache-control"],
          cors: response.headers["access-control-allow-origin"] ?? null,
        });
      });
    });
    request.on("error", reject);
    request.end();
  });
}

afterEach(async () => {
  await Promise.all(servers.splice(0).map((server) => new Promise((resolve) => server.close(() => resolve(null)))));
  for (const cleanup of cleanups.splice(0)) cleanup();
});

describe("static files", () => {
  it("serves index.html with no-store and SPA fallback for extensionless paths", async () => {
    const { base } = await startWithBuild();
    const index = await raw(base, "/");
    expect(index.status).toBe(200);
    expect(index.text).toBe("<html>fleet</html>");
    expect(index.type).toBe("text/html; charset=utf-8");
    expect(index.cache).toBe("no-store");
    const spa = await raw(base, "/conversations/abc");
    expect(spa.status).toBe(200);
    expect(spa.text).toBe("<html>fleet</html>");
  });

  it("streams assets with correct content types and no CORS headers", async () => {
    const { base } = await startWithBuild();
    const js = await raw(base, "/assets/app.js");
    expect(js.status).toBe(200);
    expect(js.type).toBe("text/javascript");
    expect(js.cache).toBe("no-cache");
    expect(js.cors).toBeNull();
    const wasm = await raw(base, "/assets/core.wasm");
    expect(wasm.type).toBe("application/wasm");
    const bootstrap = await raw(base, "/flutter_bootstrap.js");
    expect(bootstrap.cache).toBe("no-store");
  });

  it("answers HEAD with headers only and 404s missing files with extensions", async () => {
    const { base } = await startWithBuild();
    const head = await raw(base, "/", "HEAD");
    expect(head.status).toBe(200);
    expect(head.text).toBe("");
    const missing = await raw(base, "/missing.txt");
    expect(missing.status).toBe(404);
  });

  it.skipIf(process.getuid?.() === 0)("stat 之后读不出来的文件掐断连接，服务不崩", async () => {
    const { base, web } = await startWithBuild();
    const locked = join(web, "assets", "locked.png");
    writeFileSync(locked, "png-bytes");
    chmodSync(locked, 0o000);
    try {
      await expect(raw(base, "/assets/locked.png")).rejects.toThrow(/连接被掐断|socket hang up/);
    } finally {
      chmodSync(locked, 0o600);
    }
    const js = await raw(base, "/assets/app.js");
    expect(js.status).toBe(200);
    expect(js.text).toBe("console.log(1)");
  });

  it("blocks dot segments, encoded traversal and null bytes", async () => {
    const { base } = await startWithBuild();
    for (const path of ["/.hidden", "/assets/..%2f..%2fsecret.txt", "/%00"]) {
      const response = await raw(base, path);
      expect(response.status, path).toBe(403);
      expect(response.text, path).not.toContain("outside");
    }
    // %2e%2e 在 URL 解析阶段就被归一化为上级目录，到不了 static 层——同样无泄漏
    const normalized = await raw(base, "/assets/%2e%2e/secret.txt");
    expect([403, 404]).toContain(normalized.status);
    expect(normalized.text).not.toContain("outside");
  });

  it("serves the build-missing hint when staticDir does not exist", async () => {
    const server = createFleetServer({ staticDir: "/nonexistent/fleet-web" });
    servers.push(server);
    const base = await listen(server);
    const response = await raw(base, "/");
    expect(response.status).toBe(200);
    expect(response.text).toContain("make app-build");
  });
});
