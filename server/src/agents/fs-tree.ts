import { readdirSync, statSync } from "node:fs";
import type { Dirent, Stats } from "node:fs";
import { join } from "node:path";
import { normalizeWorkspacePath } from "./store-records.js";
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
