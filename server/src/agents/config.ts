import type { AgentEntry, AgentKind } from "./types.js";

export const AGENT_KINDS: readonly AgentKind[] = ["claude-code", "codex", "workbuddy", "acp"];

export const PERMISSION_MODES: Record<AgentKind, string[]> = {
  "claude-code": ["default", "acceptEdits", "plan", "bypassPermissions"],
  workbuddy: ["default", "acceptEdits", "plan", "bypassPermissions"],
  codex: ["read-only", "auto", "full-access"],
  acp: [],
};

// 思考深度：claude CLI `--effort` 实证五档；codex 走 thread config model_reasoning_effort（0.180.0 协议枚举）
export const EFFORT_LEVELS: Record<AgentKind, string[]> = {
  "claude-code": ["low", "medium", "high", "xhigh", "max"],
  workbuddy: [],
  codex: ["minimal", "low", "medium", "high", "xhigh"],
  acp: [],
};

const BUILTIN_ENTRIES: AgentEntry[] = [
  {
    id: "claude-code",
    kind: "claude-code",
    label: "Claude Code",
    command: "claude",
    args: [],
    files: [],
    preset: false,
    // 不列 "default" 别名：界面已有「默认」项（不传 --model，走 CLI 默认），并存会重复
    models: ["opus", "sonnet", "haiku"],
  },
  { id: "codex", kind: "codex", label: "Codex", command: "codex", args: [], files: [], preset: false },
  { id: "acp-gemini", kind: "acp", label: "Gemini CLI (ACP)", command: "gemini", args: ["--experimental-acp"], files: [], preset: true },
  { id: "acp-opencode", kind: "acp", label: "OpenCode (ACP)", command: "opencode", args: ["acp"], files: [], preset: true },
];

const DEFAULT_COMMAND: Partial<Record<AgentKind, string>> = { "claude-code": "claude", codex: "codex", workbuddy: "node" };

function nonEmpty(value: unknown): value is string {
  return typeof value === "string" && value.length > 0;
}

function stringList(value: unknown): string[] | undefined {
  return Array.isArray(value) ? (value as unknown[]).filter((item): item is string => typeof item === "string") : undefined;
}

function isAgentKind(value: string): value is AgentKind {
  return (AGENT_KINDS as readonly string[]).includes(value);
}

function cloneEntry(entry: AgentEntry): AgentEntry {
  const copy: AgentEntry = { ...entry, args: [...entry.args], files: [...entry.files] };
  if (entry.models !== undefined) copy.models = [...entry.models];
  return copy;
}

// 合成序：内置 → FLEET_AGENTS_CONFIG（CI/冒烟用）→ 用户表（设置页写入，最后者胜）
export function normalizeAgents(configAgents: unknown, userAgents: readonly AgentEntry[] = []): AgentEntry[] {
  const entries: AgentEntry[] = BUILTIN_ENTRIES.map(cloneEntry);
  const byId = new Map(entries.map((entry) => [entry.id, entry] as const));
  if (Array.isArray(configAgents)) {
    for (const raw of configAgents as unknown[]) {
      if (raw === null || typeof raw !== "object") continue;
      const record = raw as Record<string, unknown>;
      if (!nonEmpty(record.id)) continue;
      const existing = byId.get(record.id);
      if (existing !== undefined) {
        if (nonEmpty(record.label)) existing.label = record.label;
        if (nonEmpty(record.command)) existing.command = record.command;
        const args = stringList(record.args);
        if (args !== undefined) existing.args = args;
        const models = stringList(record.models);
        if (models !== undefined) existing.models = models;
        existing.preset = false;
        existing.files = [];
        continue;
      }
      if (typeof record.kind !== "string" || !isAgentKind(record.kind)) continue;
      const kind = record.kind;
      const command = nonEmpty(record.command) ? record.command : DEFAULT_COMMAND[kind];
      if (command === undefined) continue;
      const entry: AgentEntry = {
        id: record.id,
        kind,
        label: nonEmpty(record.label) ? record.label : record.id,
        command,
        args: stringList(record.args) ?? [],
        files: [],
        preset: false,
      };
      const models = stringList(record.models);
      if (models !== undefined) entry.models = models;
      entries.push(entry);
      byId.set(entry.id, entry);
    }
  }
  // 用户条目整体覆盖同 id（保持原位置），新条目追加
  for (const user of userAgents) {
    const copy = cloneEntry(user);
    copy.preset = false;
    copy.files = [];
    const existing = byId.get(copy.id);
    if (existing !== undefined) entries[entries.indexOf(existing)] = copy;
    else entries.push(copy);
    byId.set(copy.id, copy);
  }
  return entries;
}

export function builtinAgentIds(): string[] {
  return BUILTIN_ENTRIES.map((entry) => entry.id);
}

export function findAgent(configAgents: unknown, agentId: unknown, userAgents?: readonly AgentEntry[]): AgentEntry | undefined {
  if (typeof agentId !== "string" || agentId.length === 0) return undefined;
  return normalizeAgents(configAgents, userAgents).find((entry) => entry.id === agentId);
}
