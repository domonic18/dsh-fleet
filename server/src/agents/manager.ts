import { randomUUID } from "node:crypto";
import type { ConversationCrud } from "./conversations.js";
import { createConversationCrud } from "./conversations.js";
import { projectEvents } from "./conversation.js";
import type { DriverStartInput } from "./driver.js";
import type { EventLog } from "./event-log.js";
import { createEventLog } from "./event-log.js";
import { firstLine, truncate } from "./text.js";
import type {
  AgentEntry,
  AgentsStore,
  BroadcastListener,
  ConversationRecord,
  ConversationSnapshot,
  DeltaField,
  Driver,
  DriverExitInfo,
  MetaPatch,
  MutationResult,
  Protocol,
  ResolvedAgent,
  TranscriptEvent,
  WorkspaceRecord,
} from "./types.js";
import type { WorkspaceCrud } from "./workspaces.js";
import { createWorkspaceCrud } from "./workspaces.js";

const MAX_PROMPT = 20000;
const CANCEL_GRACE_MS = 5000;

interface Runtime {
  protocol: Protocol | undefined;
  dispose(): void;
  alive: boolean;
  cancelling: boolean;
  cancelTimer: NodeJS.Timeout | undefined;
}

export interface ManagerDeps {
  store: AgentsStore;
  startDriver(input: DriverStartInput): Driver;
  resolveAgent(agentId: string): ResolvedAgent | undefined;
  cancelGraceMs?: number;
  now?(): number;
  newId?(): string;
}

export interface AgentsManager extends WorkspaceCrud, ConversationCrud {
  prompt(conversationId: string, text: string): Promise<MutationResult>;
  cancel(conversationId: string): MutationResult;
  respond(conversationId: string, requestId: string, decision: Record<string, unknown>): MutationResult;
  snapshot(conversationId: string, since?: number): ConversationSnapshot | undefined;
  subscribe(conversationId: string, listener: BroadcastListener): () => void;
  repairStale(): Promise<void>;
  dispose(): void;
}

function describeExit(info: DriverExitInfo): string {
  if (info.error !== undefined) return `进程启动失败：${info.error.message}`;
  if (info.signal) return `Agent 进程终止（signal=${info.signal}）`;
  return `Agent 进程退出（code=${String(info.code)}）`;
}

export function createAgentsManager(deps: ManagerDeps): AgentsManager {
  const { store, startDriver, resolveAgent } = deps;
  const cancelGraceMs = deps.cancelGraceMs ?? CANCEL_GRACE_MS;
  const now = deps.now ?? ((): number => Date.now());
  const newId = deps.newId ?? ((): string => randomUUID());
  const runtimes = new Map<string, Runtime>();
  const pendingPrompts = new Set<string>();

  function iso(): string {
    return new Date(now()).toISOString();
  }

  const log: EventLog = createEventLog({ store, iso });

  function killRuntime(conversationId: string): void {
    const runtime = runtimes.get(conversationId);
    if (runtime === undefined) return;
    runtimes.delete(conversationId);
    runtime.alive = false;
    if (runtime.cancelTimer !== undefined) {
      clearTimeout(runtime.cancelTimer);
      runtime.cancelTimer = undefined;
    }
    try {
      runtime.dispose();
    } catch {
      /* ignore */
    }
  }

  function handleExit(conversationId: string, runtime: Runtime, info: DriverExitInfo): void {
    runtime.alive = false;
    if (runtimes.get(conversationId) !== runtime) return;
    runtimes.delete(conversationId);
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined || conversation.status !== "running") return;
    if (runtime.cancelling) {
      log.emitEvent(conversationId, { type: "turn-end", status: "cancelled" });
      return;
    }
    const reason = describeExit(info);
    const detail = info.stderrTail ? `${reason}\n${truncate(info.stderrTail, 2000)}` : reason;
    const itemId = `error-${newId()}`;
    log.emitEvent(conversationId, { type: "item-start", itemId, kind: "error", text: truncate(detail, 4000), status: "failed" });
    log.emitEvent(conversationId, { type: "turn-end", status: "error", error: truncate(firstLine(reason), 500) });
  }

  function startRuntime(conversation: ConversationRecord, workspace: WorkspaceRecord, entry: AgentEntry): Runtime {
    const conversationId = conversation.id;
    const runtime: Runtime = { protocol: undefined, dispose: () => {}, alive: true, cancelling: false, cancelTimer: undefined };
    const hooks = {
      emit: (event: TranscriptEvent) => {
        log.emitEvent(conversationId, event);
      },
      delta: (itemId: string, field: DeltaField, delta: string) => {
        log.delta(conversationId, { kind: "delta", itemId, field, delta });
      },
      meta: (patch: MetaPatch) => {
        log.applyMeta(conversationId, patch);
      },
    };
    runtimes.set(conversationId, runtime);
    const started = startDriver({
      entry,
      conversation,
      cwd: workspace.path,
      hooks,
      onExit: (info) => handleExit(conversationId, runtime, info),
    });
    runtime.protocol = started.protocol;
    runtime.dispose = started.dispose;
    return runtime;
  }

  async function prompt(conversationId: string, text: string): Promise<MutationResult> {
    const trimmed = text.trim();
    if (trimmed.length === 0) return { ok: false, error: "消息不能为空" };
    if (trimmed.length > MAX_PROMPT) return { ok: false, error: "消息过长" };
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    if (conversation.status === "running" || pendingPrompts.has(conversationId)) {
      return { ok: false, error: "当前对话正在运行，请等待或取消", conflict: true };
    }
    const workspace = store.getWorkspace(conversation.workspaceId);
    if (workspace === undefined) return { ok: false, error: "工作区不存在" };
    const resolved = resolveAgent(conversation.agentId);
    if (resolved === undefined) return { ok: false, error: "Agent 不存在" };
    if (!resolved.item.available) return { ok: false, error: `Agent ${resolved.item.label} 在本机不可用` };
    pendingPrompts.add(conversationId);
    try {
      const updated = { ...conversation, status: "running" as const, updatedAt: iso() };
      if (updated.title === "") updated.title = firstLine(trimmed, 60) || "新对话";
      try {
        await store.putConversation(updated);
      } catch {
        return { ok: false, error: "对话状态写入失败" };
      }
      log.broadcast(conversationId, { kind: "status", conversation: updated });
      log.emitEvent(conversationId, { type: "user-message", text: trimmed });
      log.emitEvent(conversationId, { type: "turn-start" });
      let runtime = runtimes.get(conversationId);
      if (runtime === undefined || !runtime.alive) runtime = startRuntime(updated, workspace, resolved.entry);
      if (runtime.cancelTimer !== undefined) {
        clearTimeout(runtime.cancelTimer);
        runtime.cancelTimer = undefined;
      }
      runtime.cancelling = false;
      runtime.protocol?.prompt(trimmed);
      return { ok: true };
    } finally {
      pendingPrompts.delete(conversationId);
    }
  }

  function cancel(conversationId: string): MutationResult {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    if (conversation.status !== "running") return { ok: false, error: "当前没有运行中的回合" };
    const runtime = runtimes.get(conversationId);
    if (runtime === undefined || !runtime.alive || runtime.protocol === undefined) {
      log.emitEvent(conversationId, { type: "turn-end", status: "cancelled" });
      return { ok: true };
    }
    runtime.cancelling = true;
    runtime.protocol.cancel();
    if (runtime.cancelTimer === undefined) {
      runtime.cancelTimer = setTimeout(() => {
        runtime.cancelTimer = undefined;
        if (!runtime.alive) return;
        const current = store.getConversation(conversationId);
        if (current === undefined || current.status !== "running") return;
        log.notice(conversationId, "Agent 未响应取消，已终止进程");
        log.emitEvent(conversationId, { type: "turn-end", status: "cancelled" });
        killRuntime(conversationId);
      }, cancelGraceMs);
      runtime.cancelTimer.unref();
    }
    return { ok: true };
  }

  function respond(conversationId: string, requestId: string, decision: Record<string, unknown>): MutationResult {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    const runtime = runtimes.get(conversationId);
    if (runtime === undefined || !runtime.alive || runtime.protocol === undefined) {
      return { ok: false, error: "对话未在运行" };
    }
    return runtime.protocol.respond(requestId, decision);
  }

  function snapshot(conversationId: string, since?: number): ConversationSnapshot | undefined {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return undefined;
    const records = store.listEvents(conversationId);
    const timeline = projectEvents(records.map((record) => record.event));
    const events = typeof since === "number" && Number.isFinite(since) ? records.filter((record) => record.seq > since) : records;
    const lastSeq = records.length > 0 ? (records[records.length - 1]?.seq ?? 0) : 0;
    return { conversation, events, timeline, lastSeq };
  }

  async function repairStale(): Promise<void> {
    for (const conversation of store.listConversations()) {
      if (conversation.status !== "running") continue;
      const updated = { ...conversation, status: "idle" as const, updatedAt: iso() };
      try {
        await store.putConversation(updated);
      } catch {
        /* 下次启动再修 */
      }
    }
  }

  function dispose(): void {
    for (const conversationId of [...runtimes.keys()]) killRuntime(conversationId);
    log.clearListeners();
  }

  const conversations = createConversationCrud({ store, log, resolveAgent, iso, newId, killRuntime, pendingPrompts });
  const workspaces = createWorkspaceCrud({ store, iso, deleteConversation: conversations.deleteConversation });

  return {
    ...workspaces,
    ...conversations,
    prompt,
    cancel,
    respond,
    snapshot,
    subscribe: log.subscribe,
    repairStale,
    dispose,
  };
}
