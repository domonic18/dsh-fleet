import { createReadStream } from "node:fs";
import { closeSync, existsSync, openSync, readdirSync, readSync, realpathSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve, sep } from "node:path";
import type { NativeSessionSummary } from "./claude-jsonl.js";
import { SESSION_ID_RE, createTitleTracker, parseJsonLine, userPromptText } from "./claude-jsonl.js";
import { normalizePreview } from "../preview.js";

const HEAD_BYTES = 128 * 1024;
const TAIL_BYTES = 256 * 1024;

export interface FoundNativeSession extends NativeSessionSummary {
  path: string;
}

export function realpathBest(target: string): string {
  try {
    return realpathSync(target);
  } catch {
    return resolve(target);
  }
}

export function claudeProjectRoots(env: NodeJS.ProcessEnv = process.env, home: string = homedir()): string[] {
  const roots: string[] = [];
  const custom = env.CLAUDE_CONFIG_DIR;
  if (typeof custom === "string" && custom.trim().length > 0) roots.push(join(custom, "projects"));
  roots.push(join(home, ".claude", "projects"));
  const seen = new Set<string>();
  const result: string[] = [];
  for (const root of roots) {
    const resolved = resolve(root);
    const key = realpathBest(resolved);
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(resolved);
  }
  return result;
}

function encodeBucket(path: string, unicode: boolean): string {
  return unicode ? path.replace(/[^\p{L}\p{N}]/gu, "-") : path.replace(/[^a-zA-Z0-9]/g, "-");
}

function pathVariants(workspacePath: string): string[] {
  const variants = new Set<string>();
  for (const base of [workspacePath, realpathBest(workspacePath)]) {
    for (const form of [base.normalize("NFC"), base.normalize("NFD")]) {
      variants.add(encodeBucket(form, false));
      variants.add(encodeBucket(form, true));
    }
  }
  return [...variants];
}

function bucketMatches(name: string, candidates: string[]): boolean {
  for (const candidate of candidates) {
    if (name === candidate) return true;
    // Claude 超长目录编码为 <前200字符>-<hash>：哈希算法不耦合，用前缀候选 + cwd 精确核验兜底
    if (candidate.length > 200 && name.startsWith(candidate.slice(0, 200)) && /^-[a-z0-9]+$/i.test(name.slice(200))) return true;
  }
  return false;
}

function bucketDirs(roots: readonly string[], workspacePath: string): string[] {
  const candidates = pathVariants(workspacePath);
  const dirs: string[] = [];
  for (const root of roots) {
    if (!existsSync(root)) continue;
    try {
      for (const entry of readdirSync(root, { withFileTypes: true })) {
        if (!entry.isDirectory() || !bucketMatches(entry.name, candidates)) continue;
        dirs.push(join(root, entry.name));
      }
    } catch {
      /* 无权限或目录消失时跳过该根 */
    }
  }
  return dirs;
}

function readWindow(path: string, position: number, length: number): string {
  const fd = openSync(path, "r");
  try {
    const buffer = Buffer.allocUnsafe(length);
    const read = readSync(fd, buffer, 0, length, position);
    return buffer.subarray(0, read).toString("utf8");
  } finally {
    closeSync(fd);
  }
}

function cwdMatches(lines: readonly string[], expectedCwd: string): boolean {
  for (const line of lines) {
    const obj = parseJsonLine(line);
    if (obj === undefined || typeof obj.cwd !== "string" || obj.cwd.length === 0) continue;
    if (realpathBest(obj.cwd) === expectedCwd) return true;
  }
  return false;
}

function lastTextPreview(lines: readonly string[]): string {
  for (let index = lines.length - 1; index >= 0; index--) {
    const line = lines[index];
    if (line === undefined) continue;
    const obj = parseJsonLine(line);
    if (obj === undefined) continue;
    const prompt = userPromptText(obj);
    if (prompt !== undefined) return normalizePreview(prompt);
    if (obj.type === "assistant" && obj.message !== null && typeof obj.message === "object") {
      const content = (obj.message as Record<string, unknown>).content;
      if (!Array.isArray(content)) continue;
      for (let b = content.length - 1; b >= 0; b--) {
        const block = content[b] as Record<string, unknown> | undefined;
        if (block !== undefined && block.type === "text" && typeof block.text === "string" && block.text.trim().length > 0) {
          return normalizePreview(block.text);
        }
      }
    }
  }
  return "";
}

export function summarizeSessionFile(path: string, expectedRealCwd: string): FoundNativeSession | undefined {
  let stat;
  try {
    stat = statSync(path);
  } catch {
    return undefined;
  }
  if (!stat.isFile() || stat.size === 0) return undefined;
  const sessionId = path.split(sep).pop()!.replace(/\.jsonl$/, "");
  const size = stat.size;
  try {
    const head = readWindow(path, 0, Math.min(size, HEAD_BYTES)).split("\n");
    const tailStart = Math.max(0, size - TAIL_BYTES);
    const tail = tailStart === 0 ? head : readWindow(path, tailStart, size - tailStart).split("\n").slice(1);
    if (!cwdMatches(head, expectedRealCwd) && !cwdMatches(tail, expectedRealCwd)) return undefined;
    const tracker = createTitleTracker();
    for (const line of [...head, ...tail]) {
      const obj = parseJsonLine(line);
      if (obj !== undefined) tracker.push(obj);
    }
    const title = tracker.title();
    const preview = lastTextPreview(tail.length > 0 ? tail : head) || title || "";
    const updated = stat.mtime.toISOString();
    return { sessionId, title: title ?? sessionId.slice(0, 8), preview, updatedAt: updated, path };
  } catch {
    return undefined;
  }
}

export function scanWorkspaceSessions(roots: readonly string[], workspacePath: string): FoundNativeSession[] {
  const expected = realpathBest(workspacePath);
  const found: FoundNativeSession[] = [];
  const seen = new Set<string>();
  for (const dir of bucketDirs(roots, workspacePath)) {
    try {
      for (const name of readdirSync(dir)) {
        if (!name.endsWith(".jsonl") || !SESSION_ID_RE.test(name.slice(0, -6))) continue;
        const file = join(dir, name);
        const summary = summarizeSessionFile(file, expected);
        if (summary === undefined || seen.has(summary.sessionId)) continue;
        seen.add(summary.sessionId);
        found.push(summary);
      }
    } catch {
      /* 跳过不可读桶目录 */
    }
  }
  return found.sort((a, b) => (a.updatedAt < b.updatedAt ? 1 : a.updatedAt > b.updatedAt ? -1 : 0));
}

export function findWorkspaceSessionFile(roots: readonly string[], workspacePath: string, sessionId: string): string | undefined {
  const expected = realpathBest(workspacePath);
  for (const dir of bucketDirs(roots, workspacePath)) {
    const file = join(dir, `${sessionId}.jsonl`);
    if (existsSync(file) && summarizeSessionFile(file, expected) !== undefined) return file;
  }
  return undefined;
}

// 只消费到最后一个换行符的完整行：半行写中不推进 offset，留给下次同步
export function readCompleteLinesFrom(path: string, offset: number, maxBytes: number): { lines: string[]; nextOffset: number } {
  try {
    const size = statSync(path).size;
    const start = size < offset || offset < 0 ? 0 : offset;
    const length = Math.min(size - start, maxBytes);
    if (length <= 0) return { lines: [], nextOffset: start };
    const fd = openSync(path, "r");
    let buffer: Buffer;
    try {
      buffer = Buffer.allocUnsafe(length);
      const read = readSync(fd, buffer, 0, length, start);
      buffer = buffer.subarray(0, read);
    } finally {
      closeSync(fd);
    }
    const lastNewline = buffer.lastIndexOf(10);
    if (lastNewline < 0) return { lines: [], nextOffset: start };
    return { lines: buffer.subarray(0, lastNewline).toString("utf8").split("\n"), nextOffset: start + lastNewline + 1 };
  } catch {
    return { lines: [], nextOffset: offset };
  }
}

export function isPathUnderRoots(filePath: string, roots: readonly string[]): boolean {
  const realFile = realpathBest(filePath);
  return roots.some((root) => {
    const realRoot = realpathBest(root);
    return realFile.startsWith(realRoot.endsWith(sep) ? realRoot : `${realRoot}${sep}`);
  });
}

// 流式读完整行并按回调分块消费，不把超大原生 JSONL 整体载入内存；返回最后一个换行符后的字节偏移
export async function streamCompleteLines(path: string, chunkBytes: number, onLines: (lines: string[]) => void): Promise<number> {
  let carry = Buffer.alloc(0);
  let offset = 0;
  for await (const part of createReadStream(path, { highWaterMark: chunkBytes })) {
    carry = carry.length === 0 ? Buffer.from(part) : Buffer.concat([carry, part]);
    const lastNewline = carry.lastIndexOf(10);
    if (lastNewline < 0) {
      if (carry.length > 16 * 1024 * 1024) {
        offset += carry.length;
        carry = Buffer.alloc(0);
      }
      continue;
    }
    const complete = carry.subarray(0, lastNewline).toString("utf8");
    const lines = complete.split("\n");
    offset += lastNewline + 1;
    carry = carry.subarray(lastNewline + 1);
    onLines(lines);
  }
  return offset;
}
