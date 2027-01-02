import { randomUUID } from "node:crypto";
import type { ConversationCrud } from "./conversations.js";
import { createConversationCrud } from "./conversations.js";
import { projectEvents } from "./timeline.js";
import type { ConversationSnapshot } from "./timeline.js";
import type { DriverStartInput } from "./driver.js";
import type { EventLog } from "./event-log.js";
import { createEventLog } from "./event-log.js";
import { firstLine, truncate } from "./text.js";
import type {
  AgentEntry,
  AgentsStore,
  BroadcastListener,
  ConversationRecord,
  DeltaField,
  Driver,
  DriverExitInfo,
  ItemPatch,
  MetaPatch,
  MutationResult,
  Protocol,
  ResolvedAgent,
  TranscriptEvent,
  TranscriptListener,
  WorkspaceRecord,
} from "./types.js";
import type { AttachmentStore, PromptRequest } from "./attachments.js";
import { createPromptQueue, withQueued } from "./queue.js";
import { createPromptRunner, effectiveConversation, runtimeKey } from "./prompt-runner.js";
import { collectPendingRequests } from "./pending-requests.js";
import type { WorkspaceCrud } from "./workspaces.js";
import { createWorkspaceCrud } from "./workspaces.js";
import type { NativeSessionService } from "./native/native-sessions.js";
import { createNativeSessionService } from "./native/native-sessions.js";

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
  clearQueue(conversationId: string): Promise<MutationResult>;
  cancel(conversationId: string): MutationResult;
  respond(conversationId: string, requestId: string, decision: Record<string, unknown>): MutationResult;
  // 给已存在的条目补元数据（如 IM 通道的应答出处）：走事件链，不改条目状态
  annotateItem(conversationId: string, itemId: string, patch: ItemPatch): MutationResult;
  snapshot(conversationId: string, since?: number): ConversationSnapshot | undefined;
  subscribe(conversationId: string, listener: BroadcastListener): () => void;
  onTranscript(listener: TranscriptListener): () => void;
  pendingRequests(): Record<string, number>;
  killAgentRuntimes(agentId: string): number;
  repairStale(): Promise<void>;
  hasConversation(conversationId: string): boolean;
  native: NativeSessionService;
  dispose(): void;
}

function describeExit(info: DriverExitInfo): string {
  if (info.error !== undefined) return `进程启动失败：${info.error.message}`;
  if (info.signal) return `Agent 进程终止（signal=${info.signal}）`;
  return `Agent 进程退出（code=${String(info.code)}）`;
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

  // onTurnEnd 里引用的 queue 在下方声明：闭包只在回合收尾时被调用，不在构造期
  const log: EventLog = createEventLog({
    store,
    iso,
    onTurnEnd: (conversationId, status) => queue.handleTurnEnd(conversationId, status),
  });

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
      void log.emitEvent(conversationId, { type: "turn-end", status: "cancelled" });
      return;
    }
    const reason = describeExit(info);
    const detail = info.stderrTail ? `${reason}\n${truncate(info.stderrTail, 2000)}` : reason;
    const itemId = `error-${newId()}`;
    void log.emitEvent(conversationId, { type: "item-start", itemId, kind: "error", text: truncate(detail, 4000), status: "failed" });
    void log.emitEvent(conversationId, { type: "turn-end", status: "error", error: truncate(firstLine(reason), 500) });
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
        void log.emitEvent(conversationId, event);
      },
      delta: (itemId: string, field: DeltaField, delta: string) => {
        void log.delta(conversationId, { kind: "delta", itemId, field, delta });
      },
      meta: (patch: MetaPatch) => {
        void log.applyMeta(conversationId, patch);
      },
    };
    runtimes.set(conversationId, runtime);
    const started = startDriver({
      entry,
      conversation: effective,
      cwd: workspace.path,
      extraDirs: attachmentDirs(conversationId),
      hooks,
      onExit: (info) => handleExit(conversationId, runtime, info),
    });
    runtime.protocol = started.protocol;
    runtime.dispose = started.dispose;
    return runtime;
  }

  // 必须在进程启动前把目录建出来：CLI 在首个回合时解析附加目录，那时还不存在的目录整段进程都不认
  function attachmentDirs(conversationId: string): string[] {
    const dir = attachments.ensureStagingDir(conversationId);
    return dir === undefined ? [] : [dir];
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

  // 起回合前备好进程：指纹变了重建，复用时清掉残留的取消定时器
  function prepareProtocol(conversation: ConversationRecord, workspace: WorkspaceRecord, entry: AgentEntry): Protocol | undefined {
    const effective = effectiveConversation(conversation, entry);
    let runtime = runtimes.get(conversation.id);
    if (runtime !== undefined && (!runtime.alive || runtime.entryKey !== runtimeKey(entry, effective))) {
      killRuntime(conversation.id);
      runtime = undefined;
    }
    if (runtime === undefined) runtime = startRuntime(conversation, workspace, entry);
    if (runtime.cancelTimer !== undefined) {
      clearTimeout(runtime.cancelTimer);
      runtime.cancelTimer = undefined;
    }
    runtime.cancelling = false;
    return runtime.protocol;
  }

  function cancel(conversationId: string): MutationResult {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    if (conversation.status !== "running") return { ok: false, error: "当前没有运行中的回合" };
    const runtime = runtimes.get(conversationId);
    if (runtime === undefined || !runtime.alive || runtime.protocol === undefined) {
      void log.emitEvent(conversationId, { type: "turn-end", status: "cancelled" });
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
        void log.emitEvent(conversationId, { type: "turn-end", status: "cancelled" });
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

  function annotateItem(conversationId: string, itemId: string, patch: ItemPatch): MutationResult {
    if (store.getConversation(conversationId) === undefined) return { ok: false, error: "对话不存在", notFound: true };
    void log.emitEvent(conversationId, { type: "item-update", itemId, patch });
    return { ok: true };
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
  // turn-end 落库时顺带把未 final 的条目收敛成 cancelled/interrupted，再把状态翻回 idle。
  // 排队消息不跨重启：先清掉持久化的 queued，再收尾（避免 turn-end 触发 drain 续跑旧队列）
  async function repairStale(): Promise<void> {
    for (const conversation of store.listConversations()) {
      await log.enqueue(conversation.id, async () => {
        const current = store.getConversation(conversation.id);
        if (current === undefined || current.queued === undefined) return;
        try {
          await store.putConversation(withQueued(current, []));
        } catch {
          /* 清不掉也不阻塞收尾 */
        }
      });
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

  const native = createNativeSessionService({ store, log, resolveAgent, iso, newId });

  function dispose(): void {
    native.dispose();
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

  const runDirect = createPromptRunner({ store, attachments, log, iso, pendingPrompts, resolveAgent, prepareProtocol });
  const queue = createPromptQueue({ store, log, attachments, resolveAgent, pendingPrompts, runDirect });

  // 附件路由用：软删的对话视作不存在；单文件读，不像 snapshot 要扫整条转录
  function hasConversation(conversationId: string): boolean {
    return store.getConversation(conversationId) !== undefined;
  }

  return {
    ...workspaces,
    ...conversations,
    prompt: (conversationId, input) => queue.prompt(conversationId, input),
    clearQueue: (conversationId) => queue.clear(conversationId),
    cancel,
    respond,
    annotateItem,
    snapshot,
    subscribe: log.subscribe,
    onTranscript: log.onTranscript,
    pendingRequests: () => collectPendingRequests(store),
    killAgentRuntimes,
    repairStale,
    native,
    dispose,
    hasConversation,
  };
}
