import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { vi } from "vitest";
import { createAttachmentStore } from "./attachments.js";
import type { AttachmentStore, PromptInput } from "./attachments.js";
import type { DriverStartInput } from "./driver.js";
import { createAgentsManager } from "./manager.js";
import type { AgentsManager } from "./manager.js";
import { createAgentsStore } from "./store.js";
import type {
  AgentsStore,
  ConversationRecord,
  CreateConversationInput,
  Protocol,
  ResolvedAgent,
  Result,
  Table,
  TranscriptRecord,
  WorkspaceRecord,
} from "./types.js";

function memoryTable<T>(): Table<T> {
  const map = new Map<string, T>();
  return {
    get: (key) => map.get(key),
    keys: () => [...map.keys()],
    put: async (key, value) => {
      map.set(key, value);
    },
    delete: async (key) => {
      map.delete(key);
    },
    deleteMany: async (keys) => {
      for (const key of keys) map.delete(key);
    },
  };
}

export const AGENTS: Record<string, ResolvedAgent> = {
  "claude-code": {
    entry: { id: "claude-code", kind: "claude-code", label: "Claude Code", command: "claude", args: [], files: [], preset: false },
    item: { id: "claude-code", kind: "claude-code", label: "Claude Code", available: true, installable: true, permissionModes: ["default", "acceptEdits", "plan"], efforts: ["low", "medium", "high", "xhigh", "max"] },
  },
  codex: {
    entry: { id: "codex", kind: "codex", label: "Codex", command: "codex", args: [], files: [], preset: false },
    item: { id: "codex", kind: "codex", label: "Codex", available: false, installable: true, permissionModes: ["read-only", "auto", "full-access"], efforts: ["minimal", "low", "medium", "high", "xhigh"] },
  },
};

interface FakeProtocol extends Protocol {
  prompts: string[];
  inputs: PromptInput[];
  cancels: number;
  responses: { id: string; decision: Record<string, unknown> }[];
}

export interface FakeDriver {
  protocol: FakeProtocol;
  disposed: boolean;
  dispose(): void;
}

export type DriverCall = DriverStartInput & { driver: FakeDriver };

export interface SetupCtx {
  manager: AgentsManager;
  store: AgentsStore;
  attachments: AttachmentStore;
  tables: {
    workspaces: Table<WorkspaceRecord>;
    conversations: Table<ConversationRecord>;
    transcript: Table<TranscriptRecord>;
  };
  calls: DriverCall[];
}

function makeFakeDriver(): FakeDriver {
  const protocol: FakeProtocol = {
    prompts: [],
    inputs: [],
    cancels: 0,
    responses: [],
    start: () => {},
    handleLine: () => {},
    prompt: (input) => {
      protocol.prompts.push(input.text);
      protocol.inputs.push(input);
    },
    cancel: () => {
      protocol.cancels += 1;
    },
    respond: (id, decision) => {
      protocol.responses.push({ id, decision });
      return { ok: true };
    },
  };
  const driver: FakeDriver = {
    protocol,
    disposed: false,
    dispose: vi.fn(() => {
      driver.disposed = true;
    }),
  };
  return driver;
}

export function setup(extraAgents: Record<string, ResolvedAgent> = {}): SetupCtx {
  const tables = {
    workspaces: memoryTable<WorkspaceRecord>(),
    conversations: memoryTable<ConversationRecord>(),
    transcript: memoryTable<TranscriptRecord>(),
  };
  const store = createAgentsStore(tables);
  const attachments = createAttachmentStore({ dataDir: mkdtempSync(join(tmpdir(), "aw-fixture-")) });
  const calls: DriverCall[] = [];
  function startDriver(params: DriverStartInput): FakeDriver {
    const driver = makeFakeDriver();
    calls.push({ ...params, driver });
    return driver;
  }
  let tick = 0;
  let idCounter = 0;
  const manager = createAgentsManager({
    store,
    attachments,
    startDriver,
    resolveAgent: (agentId) => extraAgents[agentId] ?? AGENTS[agentId],
    now: () => 1700000000000 + (tick += 1000),
    newId: () => `id-${String(++idCounter)}`,
  });
  return { manager, store, attachments, tables, calls };
}

export const settle = (): Promise<void> =>
  new Promise((resolve) => {
    setTimeout(() => resolve(), 0);
  });

// 测试里的操作默认成功：失败直接抛，省掉每处的 undefined 判断
export function expectOk<T extends object>(result: Result<T>): { ok: true } & T {
  if (!result.ok) throw new Error(`期望成功，实际失败：${result.error}`);
  return result;
}

export async function workspaceAndConversation(
  ctx: SetupCtx,
  input: Partial<CreateConversationInput> = {},
): Promise<{ workspace: WorkspaceRecord; conversation: ConversationRecord }> {
  const added = expectOk(await ctx.manager.addWorkspace("/tmp/work"));
  const created = expectOk(await ctx.manager.createConversation({ workspaceId: added.workspace.id, agentId: "claude-code", ...input }));
  return { workspace: added.workspace, conversation: created.conversation };
}

export function eventsOf(ctx: SetupCtx, conversationId: string): Record<string, unknown>[] {
  return ctx.store.listEvents(conversationId).map((record) => record.event as unknown as Record<string, unknown>);
}
