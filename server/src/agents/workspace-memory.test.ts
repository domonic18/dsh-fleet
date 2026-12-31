import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { MEMORY_FILE, MEMORY_MAX_BYTES, memoryFilePath, readMemory, writeMemory, WorkspaceMemoryError } from "./workspace-memory.js";

const roots: string[] = [];

function tempRoot(): string {
  const root = mkdtempSync(join(tmpdir(), "fleet-memory-"));
  roots.push(root);
  return root;
}

function statusOf(call: () => unknown): number {
  try {
    call();
  } catch (error) {
    expect(error).toBeInstanceOf(WorkspaceMemoryError);
    return (error as WorkspaceMemoryError).status;
  }
  throw new Error("expected WorkspaceMemoryError");
}

afterEach(() => {
  while (roots.length > 0) {
    const root = roots.pop();
    if (root !== undefined) rmSync(root, { recursive: true, force: true });
  }
});

describe("workspace memory", () => {
  it("空目录读取：不存在且内容为空，CLAUDE.md 也缺省", () => {
    const root = tempRoot();
    expect(readMemory(root)).toEqual({
      path: join(root, MEMORY_FILE),
      exists: false,
      content: "",
      claudeMd: { exists: false, importsAgents: false },
    });
  });

  it("写入生成 AGENTS.md 与只含 @AGENTS.md 的 CLAUDE.md；不留临时文件", () => {
    const root = tempRoot();
    const view = writeMemory(root, "- 偏好 pnpm\n");
    expect(view).toEqual({
      path: join(root, MEMORY_FILE),
      exists: true,
      content: "- 偏好 pnpm\n",
      claudeMd: { exists: true, importsAgents: true },
    });
    expect(readFileSync(join(root, "CLAUDE.md"), "utf8")).toBe("@AGENTS.md\n");
    expect(readdirSync(root).sort()).toEqual(["AGENTS.md", "CLAUDE.md"]);
  });

  it("用户自己的 CLAUDE.md 不被改写，只报告是否已引用 AGENTS.md", () => {
    const root = tempRoot();
    writeFileSync(join(root, "CLAUDE.md"), "# 项目说明\n");
    expect(writeMemory(root, "x").claudeMd).toEqual({ exists: true, importsAgents: false });
    expect(readFileSync(join(root, "CLAUDE.md"), "utf8")).toBe("# 项目说明\n");
    writeFileSync(join(root, "CLAUDE.md"), "见 @./AGENTS.md 与 @AGENTS.md\n");
    expect(readMemory(root).claudeMd).toEqual({ exists: true, importsAgents: true });
    writeFileSync(join(root, "CLAUDE.md"), "`@AGENTS.md` 只是代码");
    expect(readMemory(root).claudeMd.importsAgents).toBe(false);
  });

  it("清空删除 AGENTS.md 与生成的 CLAUDE.md，用户 CLAUDE.md 保留", () => {
    const root = tempRoot();
    writeMemory(root, "x");
    writeMemory(root, "   \n");
    expect(existsSync(join(root, MEMORY_FILE))).toBe(false);
    expect(existsSync(join(root, "CLAUDE.md"))).toBe(false);
    writeFileSync(join(root, "CLAUDE.md"), "# 我的\n");
    writeMemory(root, "y");
    writeMemory(root, "");
    expect(readFileSync(join(root, "CLAUDE.md"), "utf8")).toBe("# 我的\n");
  });

  it("目录不存在 404、超 64KB 413、AGENTS.md 不是文件 500", () => {
    expect(statusOf(() => readMemory(join(tempRoot(), "missing")))).toBe(404);
    const root = tempRoot();
    expect(statusOf(() => writeMemory(root, "x".repeat(MEMORY_MAX_BYTES + 1)))).toBe(413);
    const fileRoot = tempRoot();
    writeFileSync(join(fileRoot, "file"), "");
    expect(statusOf(() => readMemory(join(fileRoot, "file")))).toBe(404);
    mkdirSync(join(root, MEMORY_FILE));
    expect(statusOf(() => readMemory(root))).toBe(500);
    expect(statusOf(() => writeMemory(root, "x"))).toBe(500);
    expect(memoryFilePath(root)).toBe(join(root, MEMORY_FILE));
  });
});
