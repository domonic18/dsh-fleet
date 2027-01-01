import { readdirSync, readFileSync, renameSync } from "node:fs";
import type { Dirent } from "node:fs";
import { mkdir, rename, rm, rmdir, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { dirname, join, resolve, sep } from "node:path";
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

  function pathOf(key: string): string | undefined {
    const target = resolve(dir, `${key}.json`);
    return target.startsWith(`${resolve(dir)}${sep}`) ? target : undefined;
  }

  function get(key: string): T | undefined {
    const path = pathOf(key);
    if (path === undefined) return undefined;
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

  // prefix 最后一段 / 之前是子目录、之后是文件名前缀：转录键 <conversationId>/<seq> 只读该对话的子目录
  function keysUnder(prefix: string): string[] {
    const cut = prefix.lastIndexOf("/");
    const dirPart = cut < 0 ? "" : prefix.slice(0, cut);
    const namePrefix = prefix.slice(cut + 1);
    const base = dirPart.length === 0 ? "" : `${dirPart}/`;
    let names: string[];
    try {
      names = readdirSync(dirPart.length === 0 ? dir : join(dir, dirPart));
    } catch {
      return [];
    }
    const found: string[] = [];
    for (const name of names) {
      if (name.endsWith(".json") && name.startsWith(namePrefix)) found.push(`${base}${name.slice(0, -5)}`);
    }
    return found.sort();
  }

  function keys(prefix?: string): string[] {
    if (prefix !== undefined) return keysUnder(prefix);
    const found: string[] = [];
    walk(dir, "", found);
    return found.sort();
  }

  function list(prefix: string): T[] {
    const values: T[] = [];
    for (const key of keysUnder(prefix)) {
      const value = get(key);
      if (value !== undefined) values.push(value);
    }
    return values;
  }

  async function put(key: string, value: T): Promise<void> {
    const target = pathOf(key);
    if (target === undefined) throw new Error("存储键越界");
    await mkdir(dirname(target), { recursive: true });
    // 同目录临时文件 + rename，读者永远看不到半截 JSON
    const tmp = `${target}.tmp-${process.pid}-${(tmpCounter += 1)}`;
    // 0600：设备表可能含 SSH 密码等敏感字段，记录文件一律仅属主可读写
    await writeFile(tmp, JSON.stringify(value), { encoding: "utf8", mode: 0o600 });
    await rename(tmp, target);
  }

  async function del(key: string): Promise<void> {
    const target = pathOf(key);
    if (target === undefined) return;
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

  return { get, keys, list, put, delete: del, deleteMany };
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
