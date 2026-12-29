import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { listEntries } from "./fs-tree.js";

const cleanups: (() => void)[] = [];

afterEach(() => {
  for (const cleanup of cleanups.splice(0)) cleanup();
});

function tempDir(): string {
  const dir = mkdtempSync(join(tmpdir(), "fleet-tree-"));
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

describe("listEntries", () => {
  it("目录先排、名称排序，带 kind/size/mtime，隐藏 .git", () => {
    const root = tempDir();
    mkdirSync(join(root, "zeta"));
    mkdirSync(join(root, "alpha"));
    writeFileSync(join(root, "b.txt"), "hello");
    writeFileSync(join(root, "a.md"), "x");
    mkdirSync(join(root, ".git"));
    writeFileSync(join(root, ".git", "HEAD"), "ref");
    const listing = listEntries(root);
    expect(listing.ok).toBe(true);
    if (!listing.ok) return;
    expect(listing.path).toBe(root);
    expect(listing.truncated).toBe(false);
    expect(listing.entries.map((entry) => [entry.name, entry.kind])).toEqual([
      ["alpha", "dir"],
      ["zeta", "dir"],
      ["a.md", "file"],
      ["b.txt", "file"],
    ]);
    const file = listing.entries.find((entry) => entry.name === "b.txt");
    expect(file?.size).toBe(5);
    expect(file?.mtime).toBeGreaterThan(0);
    expect(listing.entries.find((entry) => entry.name === "alpha")?.path).toBe(join(root, "alpha"));
  });

  it("符号链接按指向目标分类，断链按文件列出", () => {
    const root = tempDir();
    const target = tempDir();
    symlinkSync(target, join(root, "link-dir"));
    symlinkSync(join(root, "missing"), join(root, "broken"));
    const listing = listEntries(root);
    expect(listing.ok).toBe(true);
    if (!listing.ok) return;
    expect(listing.entries.map((entry) => [entry.name, entry.kind, entry.size])).toEqual([
      ["link-dir", "dir", 0],
      ["broken", "file", 0],
    ]);
  });

  it("单目录超过 500 项截断并标记", () => {
    const root = tempDir();
    for (let i = 0; i < 505; i++) writeFileSync(join(root, `f${String(i).padStart(3, "0")}`), "");
    const listing = listEntries(root);
    expect(listing.ok).toBe(true);
    if (!listing.ok) return;
    expect(listing.entries).toHaveLength(500);
    expect(listing.truncated).toBe(true);
    expect(listing.entries.at(-1)?.name).toBe("f499");
  });

  it("相对路径 / 不存在 / 不是目录 / 含 NUL 返回错误", () => {
    expect(listEntries("relative/path")).toEqual({ ok: false, error: "路径须为绝对路径" });
    expect(listEntries("/nonexistent/fleet-tree/path")).toEqual({ ok: false, error: "路径不存在或无法访问" });
    const root = tempDir();
    const file = join(root, "file.txt");
    writeFileSync(file, "x");
    expect(listEntries(file)).toEqual({ ok: false, error: "路径不是目录" });
    expect(listEntries("/tmp\0/evil")).toEqual({ ok: false, error: "路径须为绝对路径" });
  });
});
