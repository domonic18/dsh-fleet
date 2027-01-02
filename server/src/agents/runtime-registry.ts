import type { DriverStartInput } from "./driver.js";
import type { EventLog } from "./event-log.js";
import { firstLine, truncate } from "./text.js";
import { effectiveConversation, runtimeKey } from "./prompt-runner.js";
import type {
  AgentEntry,
  AgentsStore,
  ConversationRecord,
  DeltaField,
  Driver,
  DriverExitInfo,
  MetaPatch,
  MutationResult,
  Protocol,
  TranscriptEvent,
  WorkspaceRecord,
} from "./types.js";
import type { AttachmentStore } from "./attachments.js";

interface Runtime {
  protocol: Protocol | undefined;
  dispose(): void;
  alive: boolean;
  cancelling: boolean;
  cancelTimer: NodeJS.Timeout | undefined;
  agentId: string;
  entryKey: string;
}

export interface RuntimeRegistryDeps {
  store: AgentsStore;
  log: EventLog;
  attachments: AttachmentStore;
  startDriver(input: DriverStartInput): Driver;
  cancelGraceMs: number;
  newId(): string;
  isPromptPending(conversationId: string): boolean;
}

// 子进程运行时表与生命周期：复用/按 entryKey 重建、取消宽限 SIGKILL、进程退出补收尾事件、按 Agent 回收空闲进程
export function createRuntimeRegistry(deps: RuntimeRegistryDeps) {
  const { store, log, attachments, startDriver, cancelGraceMs, newId } = deps;
  const runtimes = new Map<string, Runtime>();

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
      if (runtime.agentId !== agentId || deps.isPromptPending(conversationId)) continue;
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

  function disposeAll(): void {
    for (const conversationId of [...runtimes.keys()]) killRuntime(conversationId);
  }

  return { killRuntime, killAgentRuntimes, prepareProtocol, cancel, respond, disposeAll };
}

function describeExit(info: DriverExitInfo): string {
  if (info.error !== undefined) return `进程启动失败：${info.error.message}`;
  if (info.signal) return `Agent 进程终止（signal=${info.signal}）`;
  return `Agent 进程退出（code=${String(info.code)}）`;
}
