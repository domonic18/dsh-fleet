import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import type { AgentsService } from "../agents/service.js";
import { createWorkspaceFiles } from "../agents/workspace-files.js";
import { startAgentsServer } from "./agents-routes-fixture.js";
import { json, post, raw } from "./http-fixture.js";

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

  it("fs/find：按文件名找文件，跳过 node_modules；相对路径 400", async () => {
    const { base } = await startAgentsServer(cleanups);
    const dir = mkdtempSync(join(tmpdir(), "fleet-find-routes-"));
    cleanups.push(async () => rmSync(dir, { recursive: true, force: true }));
    mkdirSync(join(dir, "src"));
    mkdirSync(join(dir, "node_modules", "pkg"), { recursive: true });
    writeFileSync(join(dir, "src", "app.ts"), "");
    writeFileSync(join(dir, "node_modules", "pkg", "app.js"), "");
    const found = json((await post(base, "/api/agents/fs/find", { path: dir, query: "app" })).text);
    expect(found).toEqual({ ok: true, paths: ["src/app.ts"], truncated: false });
    expect((await post(base, "/api/agents/fs/find", { path: "relative", query: "app" })).status).toBe(400);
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

  // 文件读写只对已登记机器人目录开放：测试把 files 换成以临时目录为根的实现
  function useRoot(service: AgentsService, root: string) {
    const dataDir = mkdtempSync(join(tmpdir(), "fleet-files-routes-"));
    cleanups.push(async () => rmSync(dataDir, { recursive: true, force: true }));
    service.files = createWorkspaceFiles({ dataDir, roots: () => [root] });
  }

  const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0]);

  it("fs/read：文本内容原样下发；目录之外 403、相对路径 400", async () => {
    const { base, service } = await startAgentsServer(cleanups);
    const dir = mkdtempSync(join(tmpdir(), "fleet-read-routes-"));
    const other = mkdtempSync(join(tmpdir(), "fleet-read-outside-"));
    cleanups.push(async () => rmSync(dir, { recursive: true, force: true }), async () => rmSync(other, { recursive: true, force: true }));
    useRoot(service, dir);
    writeFileSync(join(dir, "a.md"), "你好");
    writeFileSync(join(other, "secret.txt"), "s");
    const result = json((await post(base, "/api/agents/fs/read", { path: join(dir, "a.md") })).text);
    expect(result).toEqual({ ok: true, file: { kind: "text", path: join(dir, "a.md"), name: "a.md", size: 6, mtime: expect.any(Number), content: "你好", truncated: false } });
    const outside = await post(base, "/api/agents/fs/read", { path: join(other, "secret.txt") });
    expect(outside.status).toBe(403);
    expect(json(outside.text).error).toBe("只能访问机器人目录内的文件");
    expect((await post(base, "/api/agents/fs/read", { path: "relative.md" })).status).toBe(400);
    expect((await post(base, "/api/agents/fs/read", {})).status).toBe(400);
  });

  it("fs/file：图片字节与魔数类型一致并带 CSP；非图片 415；缺参 400", async () => {
    const { base, service } = await startAgentsServer(cleanups);
    const dir = mkdtempSync(join(tmpdir(), "fleet-image-routes-"));
    cleanups.push(async () => rmSync(dir, { recursive: true, force: true }));
    useRoot(service, dir);
    writeFileSync(join(dir, "p.png"), PNG);
    writeFileSync(join(dir, "n.txt"), "x");
    const url = `${base.origin}/api/agents/fs/file?path=${encodeURIComponent(join(dir, "p.png"))}`;
    const response = await fetch(url);
    expect(response.status).toBe(200);
    expect(response.headers.get("content-type")).toBe("image/png");
    expect(response.headers.get("content-security-policy")).toContain("default-src 'none'");
    expect(Buffer.from(await response.arrayBuffer()).equals(PNG)).toBe(true);
    expect((await fetch(`${base.origin}/api/agents/fs/file?path=${encodeURIComponent(join(dir, "n.txt"))}`)).status).toBe(415);
    expect((await fetch(`${base.origin}/api/agents/fs/file`)).status).toBe(400);
    expect((await raw(base, "POST", "/api/agents/fs/file", { "content-type": "application/json" }, "{}")).status).toBe(404);
  });

  it("fs/create → rename → delete → restore 全链路；重名 409、kind 不合法 400", async () => {
    const { base, service } = await startAgentsServer(cleanups);
    const dir = mkdtempSync(join(tmpdir(), "fleet-mutate-routes-"));
    cleanups.push(async () => rmSync(dir, { recursive: true, force: true }));
    useRoot(service, dir);
    const created = json((await post(base, "/api/agents/fs/create", { path: join(dir, "docs"), kind: "dir" })).text);
    expect(created).toEqual({ ok: true, path: join(dir, "docs") });
    expect(existsSync(join(dir, "docs")) && readdirSync(join(dir, "docs")).length === 0, "目录已建且为空").toBe(true);
    const file = join(dir, "docs", "a.md");
    expect(json((await post(base, "/api/agents/fs/create", { path: file, kind: "file" })).text)).toEqual({ ok: true, path: file });
    writeFileSync(file, "内容");
    expect((await post(base, "/api/agents/fs/create", { path: file, kind: "file" })).status).toBe(409);
    expect((await post(base, "/api/agents/fs/create", { path: file, kind: "symlink" })).status).toBe(400);

    const renamed = join(dir, "docs", "b.md");
    expect(json((await post(base, "/api/agents/fs/rename", { path: file, name: "b.md" })).text)).toEqual({ ok: true, path: renamed });
    expect((await post(base, "/api/agents/fs/rename", { path: renamed, name: "b.md" })).status).toBe(200);
    expect((await post(base, "/api/agents/fs/rename", { path: dir, name: "x" })).status).toBe(400);

    const removed = json((await post(base, "/api/agents/fs/delete", { path: renamed })).text);
    expect(removed.ok).toBe(true);
    expect(existsSync(renamed)).toBe(false);
    const tree = json((await post(base, "/api/agents/fs/tree", { path: join(dir, "docs") })).text);
    expect((tree.entries as unknown[]).map((entry) => (entry as { name: string }).name)).toEqual([]);
    expect(json((await post(base, "/api/agents/fs/restore", { token: removed.token })).text)).toEqual({ ok: true, path: renamed });
    expect(readFileSync(renamed, "utf8")).toBe("内容");
    expect((await post(base, "/api/agents/fs/restore", { token: removed.token })).status).toBe(404);
    expect((await post(base, "/api/agents/fs/delete", { path: renamed })).status).toBe(200);
    expect((await post(base, "/api/agents/fs/delete", { path: dir })).status).toBe(400);
  });
});
