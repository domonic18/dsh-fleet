import { readdirSync, statSync } from "node:fs";
import { readdir, stat } from "node:fs/promises";
import type { Dirent, Stats } from "node:fs";
import { join } from "node:path";
import { normalizeWorkspacePath } from "./paths.js";
import type { Result } from "./types.js";

const MAX_ENTRIES = 500;
// .git 内部结构对工作台无意义且体量大；其余 dotfile 照常列出、由 UI 淡化
const HIDDEN_NAMES = new Set([".git"]);

export interface FileTreeEntry {
  name: string;
  path: string;
  kind: "file" | "dir";
  size: number;
  mtime: number;
}

export type FileTreeListing = Result<{ path: string; entries: FileTreeEntry[]; truncated: boolean }>;

const MAX_FIND_RESULTS = 200;
const MAX_FIND_DEPTH = 16;
const MAX_FIND_VISITED = 50000;
// 过滤定位时跳过的目录：体量大且几乎不会去翻（树本身照常列出）
const IGNORED_DIRECTORIES = new Set([
  ".git",
  "node_modules",
  "build",
  "dist",
  "out",
  "target",
  "coverage",
  ".dart_tool",
  ".next",
  ".nuxt",
  ".svelte-kit",
  ".turbo",
  ".cache",
  ".venv",
  "venv",
  "__pycache__",
  ".pytest_cache",
  ".mypy_cache",
  ".gradle",
  ".idea",
]);

export type FileFindListing = Result<{ paths: string[]; truncated: boolean }>;

async function isFile(path: string): Promise<boolean> {
  try {
    return (await stat(path)).isFile();
  } catch {
    return false;
  }
}

// 按文件名子串（不区分大小写）递归找文件，返回相对 root 的路径：前缀命中优先，其次路径短的。
// 广度优先；跳过 IGNORED_DIRECTORIES，不进符号链接目录（防环），读不了的目录当作空
export async function findEntries(inputPath: string, query: string): Promise<FileFindListing> {
  const root = normalizeWorkspacePath(inputPath);
  if (root === undefined) return { ok: false, error: "路径须为绝对路径" };
  const needle = query.trim().toLowerCase();
  if (needle.length === 0) return { ok: true, paths: [], truncated: false };
  const matches: { path: string; prefix: boolean }[] = [];
  const queue: { dir: string; rel: string; depth: number }[] = [{ dir: root, rel: "", depth: 0 }];
  let visited = 0;
  let exhausted = false;
  while (queue.length > 0 && !exhausted) {
    const current = queue.shift();
    if (current === undefined) break;
    let dirents: Dirent[];
    try {
      dirents = await readdir(current.dir, { withFileTypes: true });
    } catch {
      continue;
    }
    for (const dirent of dirents) {
      visited += 1;
      if (visited > MAX_FIND_VISITED) {
        exhausted = true;
        break;
      }
      const rel = `${current.rel}${dirent.name}`;
      if (dirent.isDirectory()) {
        if (!IGNORED_DIRECTORIES.has(dirent.name) && current.depth < MAX_FIND_DEPTH) {
          queue.push({ dir: join(current.dir, dirent.name), rel: `${rel}/`, depth: current.depth + 1 });
        }
        continue;
      }
      if (!dirent.isFile() && !(dirent.isSymbolicLink() && (await isFile(join(current.dir, dirent.name))))) continue;
      const name = dirent.name.toLowerCase();
      if (name.includes(needle)) matches.push({ path: rel, prefix: name.startsWith(needle) });
    }
  }
  matches.sort((a, b) => Number(b.prefix) - Number(a.prefix) || a.path.length - b.path.length || a.path.localeCompare(b.path));
  const truncated = exhausted || matches.length > MAX_FIND_RESULTS;
  return { ok: true, paths: matches.slice(0, MAX_FIND_RESULTS).map((match) => match.path), truncated };
}

export function listEntries(inputPath: string): FileTreeListing {
  const path = normalizeWorkspacePath(inputPath);
  if (path === undefined) return { ok: false, error: "路径须为绝对路径" };
  let stat: Stats;
  try {
    stat = statSync(path);
  } catch {
    return { ok: false, error: "路径不存在或无法访问" };
  }
  if (!stat.isDirectory()) return { ok: false, error: "路径不是目录" };
  let dirents: Dirent[];
  try {
    dirents = readdirSync(path, { withFileTypes: true });
  } catch {
    return { ok: false, error: "无法读取目录" };
  }
  const entries: FileTreeEntry[] = [];
  for (const dirent of dirents) {
    if (HIDDEN_NAMES.has(dirent.name)) continue;
    let info: Stats | undefined;
    try {
      info = statSync(join(path, dirent.name));
    } catch {
      info = undefined;
    }
    // 符号链接按指向的目标分类；断链按 0 字节文件列出
    const kind = info?.isDirectory() ? "dir" : "file";
    entries.push({
      name: dirent.name,
      path: join(path, dirent.name),
      kind,
      size: kind === "file" ? (info?.size ?? 0) : 0,
      mtime: Math.floor(info?.mtimeMs ?? 0),
    });
  }
  entries.sort((a, b) => (a.kind === b.kind ? a.name.localeCompare(b.name) : a.kind === "dir" ? -1 : 1));
  const truncated = entries.length > MAX_ENTRIES;
  return { ok: true, path, entries: truncated ? entries.slice(0, MAX_ENTRIES) : entries, truncated };
}
