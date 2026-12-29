import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { startAgentsServer } from "./agents-routes-fixture.js";
import { json, post, raw } from "./testkit.js";

const cleanups: (() => Promise<void>)[] = [];

afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
});

describe("agents fs routes", () => {
  it("fs/list 迁出后仍可用：只列目录、相对路径 400", async () => {
    const { base } = await startAgentsServer(cleanups);
    const dir = mkdtempSync(join(tmpdir(), "fleet-fs-routes-"));
    cleanups.push(async () => rmSync(dir, { recursive: true, force: true }));
    mkdirSync(join(dir, "sub"));
    writeFileSync(join(dir, "a.txt"), "x");
    const listing = json((await post(base, "/api/agents/fs/list", { path: dir })).text);
    expect(listing).toEqual({ ok: true, path: dir, parent: join(dir, ".."), dirs: [{ name: "sub", path: join(dir, "sub") }] });
    expect((await post(base, "/api/agents/fs/list", { path: "relative" })).status).toBe(400);
  });

  it("fs/tree：目录先排、文件带大小，隐藏 .git；相对 / 不存在 400", async () => {
    const { base } = await startAgentsServer(cleanups);
    const dir = mkdtempSync(join(tmpdir(), "fleet-tree-routes-"));
    cleanups.push(async () => rmSync(dir, { recursive: true, force: true }));
    mkdirSync(join(dir, "z"));
    mkdirSync(join(dir, ".git"));
    writeFileSync(join(dir, ".git", "HEAD"), "ref");
    writeFileSync(join(dir, "b.txt"), "hello");
    const tree = json((await post(base, "/api/agents/fs/tree", { path: dir })).text);
    expect(tree).toEqual({
      ok: true,
      path: dir,
      truncated: false,
      entries: [
        { name: "z", path: join(dir, "z"), kind: "dir", size: 0, mtime: expect.any(Number) },
        { name: "b.txt", path: join(dir, "b.txt"), kind: "file", size: 5, mtime: expect.any(Number) },
      ],
    });
    const relative = await post(base, "/api/agents/fs/tree", { path: "relative" });
    expect(relative.status).toBe(400);
    expect(json(relative.text).error).toBe("路径须为绝对路径");
    expect((await post(base, "/api/agents/fs/tree", { path: "/nonexistent/fleet-tree" })).status).toBe(400);
  });

  it("git/status：经 service 取状态原样下发；相对路径 400 且不调用", async () => {
    const { base, service } = await startAgentsServer(cleanups);
    const calls: string[] = [];
    service.gitStatus = async (path) => {
      calls.push(path);
      return { kind: "repository", root: "/repo", entries: [{ path: "a.txt", code: "M" }], truncated: false };
    };
    const result = json((await post(base, "/api/agents/git/status", { path: "/repo/sub" })).text);
    expect(result).toEqual({
      ok: true,
      status: { kind: "repository", root: "/repo", entries: [{ path: "a.txt", code: "M" }], truncated: false },
    });
    expect(calls).toEqual(["/repo/sub"]);

    service.gitStatus = async () => ({ kind: "unavailable", reason: "not-repository" });
    expect(json((await post(base, "/api/agents/git/status", { path: "/repo/sub" })).text).status).toEqual({
      kind: "unavailable",
      reason: "not-repository",
    });

    const before = calls.length;
    const relative = await post(base, "/api/agents/git/status", { path: "relative" });
    expect(relative.status).toBe(400);
    expect(json(relative.text).error).toBe("路径须为绝对路径");
    expect(calls).toHaveLength(before);
    expect((await raw(base, "GET", "/api/agents/git/status?path=/repo")).status).toBe(404);
  });
});
