import { mkdtempSync, readFileSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createServer } from "node:http";
import { describe, expect, it } from "vitest";
import { listenWithFallback, writeRunnerHostFile } from "./host-file.js";
import { listen } from "../server.js";

describe("runner host.json 与端口", () => {
  it("写 host.json：版本 / 端口 / pid / 令牌 / 时间，权限 0600", async () => {
    const dir = mkdtempSync(join(tmpdir(), "fleet-runner-host-"));
    await writeRunnerHostFile(8901, "a".repeat(64), dir);
    const host = JSON.parse(readFileSync(join(dir, "host.json"), "utf8")) as { version: string; port: number; pid: number; token: string; startedAt: string };
    expect(host.port).toBe(8901);
    expect(host.token).toBe("a".repeat(64));
    expect(statSync(join(dir, "host.json")).mode & 0o777).toBe(0o600);
    expect(host.pid).toBe(process.pid);
    expect(host.version).toMatch(/^\d+\.\d+\.\d+/);
    expect(Number.isNaN(Date.parse(host.startedAt))).toBe(false);
  });

  it("默认端口被占用自动顺延", async () => {
    const first = createServer();
    const base = await listen(first);
    const second = createServer();
    const fallback = await listenWithFallback(second, Number(base.port));
    expect(Number(fallback.port)).toBe(Number(base.port) + 1);
    first.closeAllConnections();
    second.closeAllConnections();
    await new Promise<void>((resolve) => first.close(() => resolve()));
    await new Promise<void>((resolve) => second.close(() => resolve()));
  });
});
