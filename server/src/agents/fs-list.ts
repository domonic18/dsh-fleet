import { accessSync, constants, readdirSync, realpathSync, statSync } from "node:fs";
import type { Dirent, Stats } from "node:fs";
import { homedir } from "node:os";
import { delimiter, dirname, isAbsolute, join } from "node:path";
import type { Probe } from "./catalog.js";
import { normalizeWorkspacePath } from "./store-records.js";
import type { WorkspaceRecord } from "./types.js";

const MAX_DIRS = 500;

export interface DirectoryEntry {
  name: string;
  path: string;
}

export type DirectoryListing =
  | { ok: false; error: string }
  | { ok: true; path: string; parent?: string; dirs: DirectoryEntry[] };

export function listDirectories(inputPath: string): DirectoryListing {
  const path = normalizeWorkspacePath(inputPath);
  if (path === undefined) return { ok: false, error: "路径须为绝对路径" };
  let stat: Stats;
  try {
    stat = statSync(path);
  } catch {
    return { ok: false, error: "路径不存在或无法访问" };
  }
  if (!stat.isDirectory()) return { ok: false, error: "路径不是目录" };
  let entries: Dirent[];
  try {
    entries = readdirSync(path, { withFileTypes: true });
  } catch {
    return { ok: false, error: "无法读取目录" };
  }
  const names: string[] = [];
  for (const entry of entries) {
    let isDir = entry.isDirectory();
    if (!isDir && entry.isSymbolicLink()) {
      try {
        isDir = statSync(join(path, entry.name)).isDirectory();
      } catch {
        isDir = false;
      }
    }
    if (isDir) names.push(entry.name);
  }
  names.sort((a, b) => a.localeCompare(b));
  const dirs = names.slice(0, MAX_DIRS).map((name) => ({ name, path: join(path, name) }));
  const parent = path === "/" ? undefined : dirname(path);
  return parent === undefined ? { ok: true, path, dirs } : { ok: true, path, parent, dirs };
}

// 下发给界面的工作区：带真实路径（解掉符号链接）。引擎回报的会话目录是真实路径，
// 而机器人路径可能经符号链接登记（macOS 的 /tmp → /private/tmp），界面按两者之一认领会话；目录已不可达时省略
export type WorkspaceView = WorkspaceRecord & { realPath?: string };

export function withRealPaths(workspaces: readonly WorkspaceRecord[]): WorkspaceView[] {
  return workspaces.map((workspace) => {
    try {
      return { ...workspace, realPath: realpathSync(workspace.path) };
    } catch {
      return { ...workspace };
    }
  });
}

export function executableFile(path: string): boolean {
  try {
    if (!statSync(path).isFile()) return false;
    accessSync(path, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

export interface FsProbe extends Probe {
  // PATH 上解析到的绝对路径（绝对命令可执行时原样返回）；找不到 undefined
  commandPath(command: string): string | undefined;
}

export function createFsProbe(env: NodeJS.ProcessEnv = process.env): FsProbe {
  function fileExists(path: string): boolean {
    if (path.length === 0) return false;
    try {
      return statSync(path).isFile();
    } catch {
      return false;
    }
  }

  function commandPath(command: string): string | undefined {
    if (command.length === 0) return undefined;
    if (command.includes("/")) return isAbsolute(command) && executableFile(command) ? command : undefined;
    const dirs = String(env.PATH ?? "")
      .split(delimiter)
      .filter((part) => part.length > 0);
    for (const dir of dirs) {
      const candidate = join(dir, command);
      if (executableFile(candidate)) return candidate;
    }
    return undefined;
  }

  return { fileExists, commandExists: (command) => commandPath(command) !== undefined, commandPath };
}

export function homeDirectory(): string {
  return homedir();
}
