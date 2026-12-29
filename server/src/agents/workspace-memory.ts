import { randomBytes } from "node:crypto";
import { readFileSync, renameSync, statSync, unlinkSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import type { WorkspaceMemoryView } from "./types.js";

// 与 dsh-agent-instructions 每条指令链的默认 maxBytes 一致：超出部分 DSH 不会加载
export const MEMORY_MAX_BYTES = 65_536;
// 读取上限对齐 dsh-agent-instructions 的 maxSourceBytes 默认值
const READ_MAX_BYTES = 1_048_576;
export const MEMORY_FILE = "AGENTS.md";
const CLAUDE_FILE = "CLAUDE.md";
// Claude Code 只读 CLAUDE.md，靠 @ 导入让它读到同一份记忆
const GENERATED_CLAUDE_MD = "@AGENTS.md\n";
const CLAUDE_IMPORT = /(^|\s)@\.?\/?AGENTS\.md(?=\s|$)/;

export class WorkspaceMemoryError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

function readText(path: string): string | undefined {
  let size: number;
  try {
    const stat = statSync(path);
    if (!stat.isFile()) throw new WorkspaceMemoryError(500, `${basename(path)} 不是普通文件`);
    size = stat.size;
  } catch (error) {
    if (error instanceof WorkspaceMemoryError) throw error;
    return undefined;
  }
  if (size > READ_MAX_BYTES) throw new WorkspaceMemoryError(413, `${basename(path)} 超过 1 MB，无法读取`);
  try {
    return readFileSync(path, "utf8");
  } catch {
    throw new WorkspaceMemoryError(500, `无法读取 ${basename(path)}`);
  }
}

function atomicWrite(path: string, content: string): void {
  const tmp = `${path}.fleet-${randomBytes(4).toString("hex")}.tmp`;
  try {
    writeFileSync(tmp, content, "utf8");
    renameSync(tmp, path);
  } catch {
    try {
      unlinkSync(tmp);
    } catch {
      /* ignore */
    }
    throw new WorkspaceMemoryError(500, `写入 ${basename(path)} 失败`);
  }
}

function removeIfPresent(path: string): void {
  try {
    unlinkSync(path);
  } catch {
    /* ignore */
  }
}

function assertDirectory(dir: string): void {
  try {
    if (!statSync(dir).isDirectory()) throw new Error("not a directory");
  } catch {
    throw new WorkspaceMemoryError(404, "工作区目录不存在");
  }
}

function claudeMdState(dir: string): WorkspaceMemoryView["claudeMd"] {
  const content = readText(join(dir, CLAUDE_FILE));
  if (content === undefined) return { exists: false, importsAgents: false };
  return { exists: true, importsAgents: CLAUDE_IMPORT.test(content) };
}

export function memoryFilePath(dir: string): string {
  return join(dir, MEMORY_FILE);
}

export function readMemory(dir: string): WorkspaceMemoryView {
  assertDirectory(dir);
  const content = readText(memoryFilePath(dir));
  return { path: memoryFilePath(dir), exists: content !== undefined, content: content ?? "", claudeMd: claudeMdState(dir) };
}

// 记忆清空 = 删除 AGENTS.md；只顺手删掉 fleet 自己生成的 CLAUDE.md，用户写的不碰
export function writeMemory(dir: string, content: string): WorkspaceMemoryView {
  assertDirectory(dir);
  if (Buffer.byteLength(content, "utf8") > MEMORY_MAX_BYTES) throw new WorkspaceMemoryError(413, "记忆内容超过 64 KB");
  const claudePath = join(dir, CLAUDE_FILE);
  if (content.trim().length === 0) {
    removeIfPresent(memoryFilePath(dir));
    if (readText(claudePath) === GENERATED_CLAUDE_MD) removeIfPresent(claudePath);
  } else {
    atomicWrite(memoryFilePath(dir), content);
    if (readText(claudePath) === undefined) atomicWrite(claudePath, GENERATED_CLAUDE_MD);
  }
  return readMemory(dir);
}
