import { join } from "node:path";
import { AGENT_KINDS, EFFORT_LEVELS, PERMISSION_MODES } from "./config.js";
import { ID_MAX_LENGTH, isSafeId } from "./ids.js";
import { MAX_MODEL } from "./limits.js";
import { createFsTable } from "./store-fs.js";
import type { FsStoreOptions } from "./store-fs.js";
import type { AgentEntry, AgentKind } from "./types.js";

const MAX_LABEL = 100;
const MAX_COMMAND = 500;
const MAX_ARG = 1000;
const MAX_LIST = 50;
const ENTRY_KEYS = new Set([
  "id",
  "kind",
  "label",
  "command",
  "args",
  "preset",
  "models",
  "defaultModel",
  "defaultPermissionMode",
  "defaultEffort",
]);

export type AgentSaveParse = { entry: AgentEntry } | { problems: string[] };

export interface AgentDirectory {
  ids(): string[];
  list(): AgentEntry[];
  get(id: string): AgentEntry | undefined;
  save(entry: AgentEntry): Promise<void>;
  remove(id: string): Promise<boolean>;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function optionalText(value: unknown, name: string, max: number): { value?: string; problem?: string } {
  if (value === undefined) return {};
  if (typeof value !== "string") return { problem: `${name} 须为字符串` };
  const trimmed = value.trim();
  if (trimmed.length === 0) return {};
  if (trimmed.length > max) return { problem: `${name} 最长 ${max} 字符` };
  return { value: trimmed };
}

function optionalList(value: unknown, name: string, maxItem: number): { list?: string[]; problem?: string } {
  if (value === undefined) return {};
  if (!Array.isArray(value)) return { problem: `${name} 须为字符串数组` };
  if (value.length > MAX_LIST) return { problem: `${name} 最多 ${MAX_LIST} 项` };
  for (const item of value) {
    if (typeof item !== "string" || item.length === 0 || item.length > maxItem) {
      return { problem: `${name} 每项须为 1-${maxItem} 字符的字符串` };
    }
  }
  return { list: [...(value as string[])] };
}

// existing 存在时 kind 不可改（驱动协议不同，改了等于换 Agent）
export function parseAgentSave(raw: unknown, existing?: AgentEntry): AgentSaveParse {
  if (!isRecord(raw)) return { problems: ["Agent 须为对象"] };
  const problems: string[] = [];
  const id = raw.id;
  if (!isSafeId(id)) problems.push(`id 须为 1-${ID_MAX_LENGTH} 位字母、数字、- 或 _`);
  let kind: AgentKind | undefined;
  if (existing !== undefined) {
    if (raw.kind !== undefined && raw.kind !== existing.kind) problems.push("已有 Agent 不能更改类型");
    kind = existing.kind;
  } else if (typeof raw.kind !== "string" || !(AGENT_KINDS as readonly string[]).includes(raw.kind)) {
    problems.push("kind 不合法");
  } else {
    kind = raw.kind as AgentKind;
  }
  const label = typeof raw.label === "string" ? raw.label.trim() : "";
  if (label.length === 0 || label.length > MAX_LABEL) problems.push(`label 须为 1-${MAX_LABEL} 字符`);
  const command = typeof raw.command === "string" ? raw.command.trim() : "";
  if (command.length === 0 || command.length > MAX_COMMAND) problems.push(`command 须为 1-${MAX_COMMAND} 字符`);
  const args = optionalList(raw.args, "args", MAX_ARG);
  if (args.problem !== undefined) problems.push(args.problem);
  const models = optionalList(raw.models, "models", MAX_MODEL);
  if (models.problem !== undefined) problems.push(models.problem);
  const defaultModel = optionalText(raw.defaultModel, "defaultModel", MAX_MODEL);
  if (defaultModel.problem !== undefined) problems.push(defaultModel.problem);
  const defaultPermissionMode = optionalText(raw.defaultPermissionMode, "defaultPermissionMode", MAX_MODEL);
  if (defaultPermissionMode.problem !== undefined) problems.push(defaultPermissionMode.problem);
  if (kind !== undefined && defaultPermissionMode.value !== undefined && !PERMISSION_MODES[kind].includes(defaultPermissionMode.value)) {
    problems.push("defaultPermissionMode 不适用该类型");
  }
  const defaultEffort = optionalText(raw.defaultEffort, "defaultEffort", MAX_MODEL);
  if (defaultEffort.problem !== undefined) problems.push(defaultEffort.problem);
  if (kind !== undefined && defaultEffort.value !== undefined && !EFFORT_LEVELS[kind].includes(defaultEffort.value)) {
    problems.push("defaultEffort 不适用该类型");
  }
  if (problems.length > 0 || kind === undefined || typeof id !== "string") return { problems };
  const entry: AgentEntry = { id, kind, label, command, args: args.list ?? [], preset: false };
  if (models.list !== undefined) entry.models = models.list;
  if (defaultModel.value !== undefined) entry.defaultModel = defaultModel.value;
  if (defaultPermissionMode.value !== undefined) entry.defaultPermissionMode = defaultPermissionMode.value;
  if (defaultEffort.value !== undefined) entry.defaultEffort = defaultEffort.value;
  return { entry };
}

export function agentProblems(record: unknown, key: string): string[] {
  if (!isRecord(record)) return ["Agent 记录不是对象"];
  const parsed = parseAgentSave(record);
  const problems = "problems" in parsed ? [...parsed.problems] : [];
  if (record.id !== key) problems.push("id 与文件名不一致");
  if (record.preset !== false) problems.push("preset 须为 false");
  // 旧版用户表记录带着恒空的依赖文件列表：容忍读入（内容须仍为空数组），后续写回不再带它
  if (record.files !== undefined && (!Array.isArray(record.files) || record.files.length > 0)) problems.push("files 须为空数组");
  for (const keyName of Object.keys(record)) {
    if (!ENTRY_KEYS.has(keyName) && keyName !== "files") problems.push(`未知字段 ${keyName}`);
  }
  return problems;
}

export function createAgentDirectory(options: FsStoreOptions): AgentDirectory {
  const dir = join(options.dataDir, "agents");
  const table = options.warn === undefined ? createFsTable<AgentEntry>({ dir }) : createFsTable<AgentEntry>({ dir, warn: options.warn });
  const warn = options.warn ?? ((): void => {});

  function get(id: string): AgentEntry | undefined {
    const record: unknown = table.get(id);
    if (record === undefined) return undefined;
    const problems = agentProblems(record, id);
    if (problems.length > 0) {
      warn(`忽略自定义 Agent ${id}：${problems.join("；")}`);
      return undefined;
    }
    const clean = { ...(record as Record<string, unknown>) };
    delete clean["files"];
    return clean as unknown as AgentEntry;
  }

  function list(): AgentEntry[] {
    const entries: AgentEntry[] = [];
    for (const id of table.keys()) {
      const entry = get(id);
      if (entry !== undefined) entries.push(entry);
    }
    return entries;
  }

  async function remove(id: string): Promise<boolean> {
    if (!table.keys().includes(id)) return false;
    await table.delete(id);
    return true;
  }

  return { ids: table.keys, list, get, save: (entry) => table.put(entry.id, entry), remove };
}
