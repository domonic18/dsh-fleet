import { randomUUID } from "node:crypto";
import type { ConversationCrud } from "./conversations.js";
import { createConversationCrud } from "./conversations.js";
import { projectEvents } from "./timeline.js";
import type { ConversationSnapshot } from "./timeline.js";
import type { DriverStartInput } from "./driver.js";
import type { EventLog } from "./event-log.js";
import { createEventLog } from "./event-log.js";
import type {
  AgentsStore,
  BroadcastListener,
  Driver,
  ItemPatch,
  MutationResult,
  ResolvedAgent,
  TranscriptListener,
} from "./types.js";
import type { AttachmentStore, PromptRequest } from "./attachments.js";
import { createPromptQueue, withQueued } from "./queue.js";
import { createPromptRunner } from "./prompt-runner.js";
import { createRuntimeRegistry } from "./runtime-registry.js";
import { collectPendingRequests } from "./pending-requests.js";
import type { WorkspaceCrud } from "./workspaces.js";
import { createWorkspaceCrud } from "./workspaces.js";
import type { NativeSessionService } from "./native/native-sessions.js";
import { createNativeSessionService } from "./native/native-sessions.js";

const CANCEL_GRACE_MS = 5000;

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

export function createAgentsManager(deps: ManagerDeps): AgentsManager {
  const { store, attachments, startDriver, resolveAgent } = deps;
  const cancelGraceMs = deps.cancelGraceMs ?? CANCEL_GRACE_MS;
  const now = deps.now ?? ((): number => Date.now());
  const newId = deps.newId ?? ((): string => randomUUID());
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

  const runtimeRegistry = createRuntimeRegistry({
    store,
    log,
    attachments,
    startDriver,
    cancelGraceMs,
    newId,
    isPromptPending: (id) => pendingPrompts.has(id),
  });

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
    runtimeRegistry.disposeAll();
    log.clearListeners();
  }

  const conversations = createConversationCrud({
    store,
    log,
    resolveAgent,
    iso,
    newId,
    killRuntime: runtimeRegistry.killRuntime,
    pendingPrompts,
    clearAttachments: attachments.clear,
  });
  const workspaces = createWorkspaceCrud({ store, iso, deleteConversation: (id) => conversations.deleteConversation(id, { hard: true }) });

  const runDirect = createPromptRunner({ store, attachments, log, iso, pendingPrompts, resolveAgent, prepareProtocol: runtimeRegistry.prepareProtocol });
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
    cancel: runtimeRegistry.cancel,
    respond: runtimeRegistry.respond,
    annotateItem,
    snapshot,
    subscribe: log.subscribe,
    onTranscript: log.onTranscript,
    pendingRequests: () => collectPendingRequests(store),
    killAgentRuntimes: runtimeRegistry.killAgentRuntimes,
    repairStale,
    native,
    dispose,
    hasConversation,
  };
}
