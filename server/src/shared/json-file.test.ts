import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { writeJsonFileAtomic, writeJsonFileAtomicSync } from "./json-file.js";

const dirs: string[] = [];
afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

function tempDir(): string {
  const dir = mkdtempSync(join(tmpdir(), "json-atomic-"));
  dirs.push(dir);
  return dir;
}

describe("writeJsonFileAtomic", () => {
  it("同步版原子落盘带 0600 权限、末尾换行且无临时文件残留", () => {
    const dir = tempDir();
    const file = join(dir, "nested", "host.json");
    writeJsonFileAtomicSync(file, { token: "t", n: 1 }, { mode: 0o600 });
    expect(JSON.parse(readFileSync(file, "utf8"))).toEqual({ token: "t", n: 1 });
    expect(readFileSync(file, "utf8").endsWith("\n")).toBe(true);
    if (process.platform !== "win32") expect(statSync(file).mode & 0o777).toBe(0o600);
    expect(readdirSync(join(dir, "nested"))).toEqual(["host.json"]);
  });

  it("异步版原子替换已有文件并支持 pretty 格式", async () => {
    const dir = tempDir();
    const file = join(dir, "state.json");
    await writeJsonFileAtomic(file, { a: 1 });
    await writeJsonFileAtomic(file, { a: 2, b: [1, 2] }, { pretty: true });
    expect(readFileSync(file, "utf8")).toBe('{\n  "a": 2,\n  "b": [\n    1,\n    2\n  ]\n}\n');
    expect(readdirSync(dir)).toEqual(["state.json"]);
  });

  it("写入失败清理临时文件并抛错", () => {
    const dir = tempDir();
    const targetDir = join(dir, "blocked");
    writeJsonFileAtomicSync(targetDir, { ok: true });
    const badFile = join(targetDir, "child.json");
    expect(existsSync(targetDir)).toBe(true);
    expect(() => writeJsonFileAtomicSync(badFile, { x: 1 })).toThrow();
    expect(readdirSync(dir)).toEqual(["blocked"]);
  });
});
