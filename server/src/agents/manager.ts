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
import { ATTACHMENT_LIMITS, resolveAttachments } from "./attachments.js";
import type { AttachmentStore, PromptRequest } from "./attachments.js";
import { collectPendingRequests } from "./pending-requests.js";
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
  agentId: string;
  entryKey: string;
}

export interface ManagerDeps {
  store: AgentsStore;
  attachments: AttachmentStore;
  startDriver(input: DriverStartInput): Driver;
  resolveAgent(agentId: string): ResolvedAgent | undefined;
  cancelGraceMs?: number;
  now?(): number;
  newId?(): string;
}

export interface AgentsManager extends WorkspaceCrud, ConversationCrud {
  prompt(conversationId: string, input: PromptRequest): Promise<MutationResult>;
  cancel(conversationId: string): MutationResult;
  respond(conversationId: string, requestId: string, decision: Record<string, unknown>): MutationResult;
  snapshot(conversationId: string, since?: number): ConversationSnapshot | undefined;
  subscribe(conversationId: string, listener: BroadcastListener): () => void;
  pendingRequests(): Record<string, number>;
  killAgentRuntimes(agentId: string): number;
  repairStale(): Promise<void>;
  hasConversation(conversationId: string): boolean;
  dispose(): void;
}

function describeExit(info: DriverExitInfo): string {
  if (info.error !== undefined) return `进程启动失败：${info.error.message}`;
  if (info.signal) return `Agent 进程终止（signal=${info.signal}）`;
  return `Agent 进程退出（code=${String(info.code)}）`;
}

// Agent 默认模型/权限只在发消息时生效：只传给驱动，不写回对话记录
function effectiveConversation(conversation: ConversationRecord, entry: AgentEntry): ConversationRecord {
  const effective = { ...conversation };
  if (effective.model === undefined && entry.defaultModel !== undefined) effective.model = entry.defaultModel;
  if (effective.permissionMode === undefined && entry.defaultPermissionMode !== undefined) {
    effective.permissionMode = entry.defaultPermissionMode;
  }
  return effective;
}

// 进程指纹：条目或生效配置变了就重建；agentSessionRef 首回合后才会写入，不算
function runtimeKey(entry: AgentEntry, conversation: ConversationRecord): string {
  return JSON.stringify([entry.kind, entry.command, entry.args, conversation.model ?? "", conversation.permissionMode ?? ""]);
}

export function createAgentsManager(deps: ManagerDeps): AgentsManager {
  const { store, attachments, startDriver, resolveAgent } = deps;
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
    const effective = effectiveConversation(conversation, entry);
    const runtime: Runtime = {
      protocol: undefined,
      dispose: () => {},
      alive: true,
      cancelling: false,
      cancelTimer: undefined,
      agentId: entry.id,
      entryKey: runtimeKey(entry, effective),
    };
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
      conversation: effective,
      cwd: workspace.path,
      hooks,
      onExit: (info) => handleExit(conversationId, runtime, info),
    });
    runtime.protocol = started.protocol;
    runtime.dispose = started.dispose;
    return runtime;
  }

  // 只回收空闲对话的进程；运行中的回合不打断，结束后下次发消息按 entryKey 重建
  function killAgentRuntimes(agentId: string): number {
    let killed = 0;
    for (const [conversationId, runtime] of [...runtimes]) {
      if (runtime.agentId !== agentId || pendingPrompts.has(conversationId)) continue;
      if (store.getConversation(conversationId)?.status === "running") continue;
      killRuntime(conversationId);
      killed += 1;
    }
    return killed;
  }

  // MAX_PROMPT 只算文本；附件 id 解析成暂存文件后再进驱动，codex 驱动不消费附件、带附件直接拒绝
  async function prompt(conversationId: string, input: PromptRequest): Promise<MutationResult> {
    const trimmed = input.text.trim();
    const attachmentIds = input.attachmentIds ?? [];
    if (trimmed.length === 0 && attachmentIds.length === 0) return { ok: false, error: "消息不能为空" };
    if (trimmed.length > MAX_PROMPT) return { ok: false, error: "消息过长" };
    if (attachmentIds.length > ATTACHMENT_LIMITS.perMessage) {
      return { ok: false, error: `每条消息最多 ${ATTACHMENT_LIMITS.perMessage} 个附件` };
    }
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
    if (attachmentIds.length > 0 && resolved.entry.kind === "codex") return { ok: false, error: "Codex 暂不支持附件" };
    pendingPrompts.add(conversationId);
    try {
      // 先解析附件再翻 running：附件缺失时直接报错，不留一个没有回合的 running 状态
      const attached = await resolveAttachments(attachments, conversationId, attachmentIds);
      if (!Array.isArray(attached)) return { ok: false, error: attached.error };
      const updated = { ...conversation, status: "running" as const, updatedAt: iso() };
      if (updated.title === "") updated.title = firstLine(trimmed, 60) || "新对话";
      try {
        await store.putConversation(updated);
      } catch {
        return { ok: false, error: "对话状态写入失败" };
      }
      log.broadcast(conversationId, { kind: "status", conversation: updated });
      // 事件只落元数据；path/data 不进转录，回放时经 attachment 路由按 id 取
      log.emitEvent(conversationId, {
        type: "user-message",
        text: trimmed,
        ...(attached.length > 0 ? { attachments: attached.map(({ id, name, kind, mimeType, size }) => ({ id, name, kind, mimeType, size })) } : {}),
      });
      log.emitEvent(conversationId, { type: "turn-start" });
      const effective = effectiveConversation(updated, resolved.entry);
      let runtime = runtimes.get(conversationId);
      if (runtime !== undefined && (!runtime.alive || runtime.entryKey !== runtimeKey(resolved.entry, effective))) {
        killRuntime(conversationId);
        runtime = undefined;
      }
      if (runtime === undefined) runtime = startRuntime(updated, workspace, resolved.entry);
      if (runtime.cancelTimer !== undefined) {
        clearTimeout(runtime.cancelTimer);
        runtime.cancelTimer = undefined;
      }
      runtime.cancelling = false;
      runtime.protocol?.prompt({ text: trimmed, attachments: attached });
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
    const timeline = projectEvents(
      records.map((record) => record.event),
      conversation.status === "running",
    );
    const events = typeof since === "number" && Number.isFinite(since) ? records.filter((record) => record.seq > since) : records;
    const lastSeq = records.length > 0 ? (records[records.length - 1]?.seq ?? 0) : 0;
    return { conversation, events, timeline, lastSeq };
  }

  // 服务退出/崩溃时被杀的回合没走到 turn-end（dispose 只杀进程不写事件）：补一条中断通知并收尾，
  // turn-end 落库时顺带把未 final 的条目收敛成 cancelled/interrupted，再把状态翻回 idle
  async function repairStale(): Promise<void> {
    for (const conversation of store.listConversations()) {
      if (conversation.status !== "running") continue;
      await log.emitEvent(conversation.id, {
        type: "item-start",
        itemId: `interrupt-${newId()}`,
        kind: "notice",
        text: "服务重启，回合被中断",
      });
      await log.emitEvent(conversation.id, { type: "turn-end", status: "cancelled" });
    }
  }

  function dispose(): void {
    for (const conversationId of [...runtimes.keys()]) killRuntime(conversationId);
    log.clearListeners();
  }

  const conversations = createConversationCrud({
    store,
    log,
    resolveAgent,
    iso,
    newId,
    killRuntime,
    pendingPrompts,
    clearAttachments: attachments.clear,
  });
  const workspaces = createWorkspaceCrud({ store, iso, deleteConversation: (id) => conversations.deleteConversation(id, { hard: true }) });

  // 附件路由用：软删的对话视作不存在；单文件读，不像 snapshot 要扫整条转录
  function hasConversation(conversationId: string): boolean {
    return store.getConversation(conversationId) !== undefined;
  }

  return {
    ...workspaces,
    ...conversations,
    prompt,
    cancel,
    respond,
    snapshot,
    subscribe: log.subscribe,
    pendingRequests: () => collectPendingRequests(store),
    killAgentRuntimes,
    repairStale,
    dispose,
    hasConversation,
  };
}
