import { readdirSync, readFileSync, renameSync } from "node:fs";
import type { Dirent } from "node:fs";
import { mkdir, rename, rm, rmdir, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { createAgentsStore } from "./store.js";
import type { AgentsStore, ConversationRecord, Table, TranscriptRecord, WorkspaceRecord } from "./types.js";

export interface FsTableOptions {
  dir: string;
  warn?(message: string): void;
}

export interface FsStoreOptions {
  dataDir: string;
  warn?(message: string): void;
}

export function defaultAgentsDataDir(): string {
  return join(homedir(), ".dsh-fleet", "data", "agents");
}

let tmpCounter = 0;

export function createFsTable<T>(options: FsTableOptions): Table<T> {
  const { dir } = options;
  const warn = options.warn ?? ((): void => {});

  function pathOf(key: string): string {
    return join(dir, `${key}.json`);
  }

  function get(key: string): T | undefined {
    const path = pathOf(key);
    let raw: string;
    try {
      raw = readFileSync(path, "utf8");
    } catch {
      return undefined;
    }
    try {
      return JSON.parse(raw) as T;
    } catch {
      try {
        renameSync(path, `${path}.corrupt`);
      } catch {
        /* 隔离失败按缺失处理 */
      }
      warn(`损坏记录已隔离：${key}`);
      return undefined;
    }
  }

  function walk(current: string, prefix: string, found: string[]): void {
    let entries: Dirent[];
    try {
      entries = readdirSync(current, { withFileTypes: true });
    } catch {
      return;
    }
    for (const entry of entries) {
      if (entry.isDirectory()) walk(join(current, entry.name), `${prefix}${entry.name}/`, found);
      else if (entry.isFile() && entry.name.endsWith(".json")) found.push(`${prefix}${entry.name.slice(0, -5)}`);
    }
  }

  function keys(): string[] {
    const found: string[] = [];
    walk(dir, "", found);
    return found.sort();
  }

  async function put(key: string, value: T): Promise<void> {
    const target = pathOf(key);
    await mkdir(dirname(target), { recursive: true });
    // 同目录临时文件 + rename，读者永远看不到半截 JSON
    const tmp = `${target}.tmp-${process.pid}-${(tmpCounter += 1)}`;
    await writeFile(tmp, JSON.stringify(value), "utf8");
    await rename(tmp, target);
  }

  async function del(key: string): Promise<void> {
    const target = pathOf(key);
    await rm(target, { force: true });
    const parent = dirname(target);
    if (parent === dir) return;
    try {
      await rmdir(parent);
    } catch {
      /* 目录非空时保留 */
    }
  }

  async function deleteMany(keys: string[]): Promise<void> {
    for (const key of keys) await del(key);
  }

  return { get, keys, put, delete: del, deleteMany };
}

export function createAgentsStoreFs(options: FsStoreOptions): AgentsStore {
  const table = (name: string): FsTableOptions =>
    options.warn === undefined ? { dir: join(options.dataDir, name) } : { dir: join(options.dataDir, name), warn: options.warn };
  return createAgentsStore({
    workspaces: createFsTable<WorkspaceRecord>(table("workspaces")),
    conversations: createFsTable<ConversationRecord>(table("conversations")),
    transcript: createFsTable<TranscriptRecord>(table("transcript")),
  });
}
