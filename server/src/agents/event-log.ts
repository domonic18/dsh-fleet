import { createTimeline } from "./timeline.js";
import { latestPreview, normalizePreview } from "./preview.js";
import { stripAnsi } from "./text.js";
import type {
  AgentsStore,
  BroadcastListener,
  BroadcastPayload,
  ConversationRecord,
  DeltaPayload,
  MetaPatch,
  NoticeCode,
  TranscriptEvent,
  TranscriptListener,
  TranscriptRecord,
  TurnEndEvent,
  TurnStatus,
} from "./types.js";

export interface EventLog {
  broadcast(conversationId: string, payload: BroadcastPayload): void;
  notice(conversationId: string, text: string, code?: NoticeCode): void;
  delta(conversationId: string, payload: DeltaPayload): Promise<void>;
  // 任务抛错时调用方拿到 reject；不接返回值的调用方（驱动回调里的 emit）等于忽略，不会变成未处理拒绝
  enqueue<T>(conversationId: string, task: () => Promise<T>): Promise<T>;
  emitEvent(conversationId: string, event: TranscriptEvent): Promise<void>;
  // 导入外部历史：显式时间戳走内部 nextSeq 缓存与广播，不触发 turn-end 的收尾/排队钩子；事件全部落盘成功后才更新对话记录
  appendImported(conversationId: string, items: readonly { at: string; event: TranscriptEvent }[], updateConversation: (current: ConversationRecord | undefined) => ConversationRecord): Promise<number>;
  // 同上但不在内部 enqueue：仅允许在 log.enqueue 任务内调用（防自等死锁）
  appendImportedInChain(conversationId: string, items: readonly { at: string; event: TranscriptEvent }[], updateConversation: (current: ConversationRecord | undefined) => ConversationRecord): Promise<number>;
  applyMeta(conversationId: string, patch: MetaPatch): Promise<void>;
  subscribe(conversationId: string, listener: BroadcastListener): () => void;
  // 每条转录事件落库成功后回调（不分会话）；返回退订函数
  onTranscript(listener: TranscriptListener): () => void;
  awaitChain(conversationId: string): Promise<unknown> | undefined;
  forget(conversationId: string): void;
  clearListeners(): void;
}

// 工具输出里的终端控制序列入库前剥掉：落库层统一处理，三套协议与 manager 的事件都走这里
function cleanOutput(event: TranscriptEvent): TranscriptEvent {
  if (event.type !== "item-start" && event.type !== "item-update" && event.type !== "item-final") return event;
  const output = event.type === "item-start" ? event.output : event.patch.output;
  if (typeof output !== "string" || !output.includes("\x1B")) return event;
  if (event.type === "item-start") return { ...event, output: stripAnsi(output) };
  return { ...event, patch: { ...event.patch, output: stripAnsi(output) } };
}

export function createEventLog(deps: { store: AgentsStore; iso(): string; onTurnEnd?(conversationId: string, status: TurnStatus): void }): EventLog {
  const { store, iso } = deps;
  const listeners = new Map<string, Set<BroadcastListener>>();
  const transcriptListeners = new Set<TranscriptListener>();
  const seqCounters = new Map<string, number>();
  const chains = new Map<string, Promise<unknown>>();

  function broadcast(conversationId: string, payload: BroadcastPayload): void {
    const set = listeners.get(conversationId);
    if (set === undefined) return;
    for (const listener of set) {
      try {
        listener(payload);
      } catch {
        /* 订阅方已断 */
      }
    }
  }

  function notice(conversationId: string, text: string, code?: NoticeCode): void {
    broadcast(conversationId, code === undefined ? { kind: "notice", text } : { kind: "notice", text, code });
  }

  // delta 走同一条串行链，保证晚于前一条 item-start 到达订阅方（itemId 会跨回合复用）
  function delta(conversationId: string, payload: DeltaPayload): Promise<void> {
    return enqueue(conversationId, async () => {
      broadcast(conversationId, payload.field === "output" ? { ...payload, delta: stripAnsi(payload.delta) } : payload);
    });
  }

  // 链尾只管排序、永不 reject：前一个任务失败不挡后面的任务，awaitChain 也不会抛。
  // 返回给调用方的是任务自己的 promise，失败如实上报
  function enqueue<T>(conversationId: string, task: () => Promise<T>): Promise<T> {
    const run = (chains.get(conversationId) ?? Promise.resolve()).then(task);
    const tail = run.catch(() => undefined);
    chains.set(conversationId, tail);
    void tail.then(() => {
      if (chains.get(conversationId) === tail) chains.delete(conversationId);
    });
    return run;
  }

  function nextSeq(conversationId: string): number {
    let seq = seqCounters.get(conversationId);
    if (seq === undefined) seq = store.nextSeq(conversationId);
    seqCounters.set(conversationId, seq + 1);
    return seq;
  }

  // 发消息即更新列表预览为用户消息：列表在回合运行中就显示最新一句
  async function applyPreview(conversationId: string, preview: string): Promise<void> {
    if (preview.length === 0) return;
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined || conversation.preview === preview) return;
    const updated = { ...conversation, preview };
    try {
      await store.putConversation(updated);
    } catch {
      return;
    }
    broadcast(conversationId, { kind: "status", conversation: updated });
  }

  async function applyTurnEnd(conversationId: string, event: TurnEndEvent): Promise<void> {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return;
    const preview = latestPreview(store.listEvents(conversationId));
    const updated = {
      ...conversation,
      status: event.status === "error" ? ("error" as const) : ("idle" as const),
      updatedAt: iso(),
      ...(preview !== undefined ? { preview } : {}),
    };
    try {
      await store.putConversation(updated);
    } catch {
      notice(conversationId, "对话状态写入失败");
      return;
    }
    broadcast(conversationId, { kind: "status", conversation: updated });
    // 回合收尾喂给排队续跑：本函数在事件链任务内，不能 await 对方的 enqueue（会死锁）
    deps.onTurnEnd?.(conversationId, event.status);
  }

  // 回合收尾前给未 final 的条目补终态，规则同投影 finalize：审批/提问 pending→cancelled，其余 interrupted。
  // 驱动正常收尾时早已补过，这里兜的是进程崩溃/被杀、无运行时取消等驱动来不及收尾的路径
  async function closeOpenItems(conversationId: string): Promise<void> {
    const timeline = createTimeline();
    for (const record of store.listEvents(conversationId)) timeline.apply(record.event);
    for (const item of timeline.items.values()) {
      if (item.finished) continue;
      const request = item.kind === "approval" || item.kind === "question";
      const status = request ? (item.status === "pending" ? "cancelled" : item.status) : "interrupted";
      await append(conversationId, { type: "item-final", itemId: item.itemId, patch: { status } });
    }
  }

  async function append(conversationId: string, event: TranscriptEvent, at = iso(), strict = false): Promise<void> {
    const seq = nextSeq(conversationId);
    const record: TranscriptRecord = { conversationId, seq, at, event: cleanOutput(event) };
    try {
      await store.appendEvent(record);
    } catch (error) {
      if (strict) {
        seqCounters.set(conversationId, seq);
        throw error;
      }
      notice(conversationId, "事件写入存储失败，刷新后可能缺失该条");
      return;
    }
    for (const listener of transcriptListeners) {
      try {
        listener(conversationId, record);
      } catch {
        /* 监听方失败不影响落库与其它订阅 */
      }
    }
    broadcast(conversationId, { kind: "event", seq, at, event: record.event });
  }

  function emitEvent(conversationId: string, event: TranscriptEvent): Promise<void> {
    return enqueue(conversationId, async () => {
      if (event.type === "turn-end") await closeOpenItems(conversationId);
      await append(conversationId, event);
      if (event.type === "user-message") await applyPreview(conversationId, normalizePreview(event.text));
      if (event.type === "turn-end") await applyTurnEnd(conversationId, event);
    });
  }

  async function appendImportedInChain(conversationId: string, items: readonly { at: string; event: TranscriptEvent }[], updateConversation: (current: ConversationRecord | undefined) => ConversationRecord): Promise<number> {
    const startSeq = nextSeq(conversationId);
    seqCounters.set(conversationId, startSeq);
    const written: number[] = [];
    let updated: ConversationRecord;
    try {
      for (let index = 0; index < items.length; index++) {
        const item = items[index] as (typeof items)[number];
        await append(conversationId, item.event, item.at, true);
        written.push(startSeq + index);
      }
      updated = updateConversation(store.getConversation(conversationId));
      await store.putConversation(updated);
    } catch (error) {
      seqCounters.set(conversationId, startSeq);
      for (const seq of written.reverse()) {
        await store.removeEvent(conversationId, seq).catch(() => undefined);
      }
      throw error;
    }
    broadcast(conversationId, { kind: "status", conversation: updated });
    return items.length;
  }

  function appendImported(conversationId: string, items: readonly { at: string; event: TranscriptEvent }[], updateConversation: (current: ConversationRecord | undefined) => ConversationRecord): Promise<number> {
    return enqueue(conversationId, () => appendImportedInChain(conversationId, items, updateConversation));
  }

  function applyMeta(conversationId: string, patch: MetaPatch): Promise<void> {
    return enqueue(conversationId, async () => {
      const conversation = store.getConversation(conversationId);
      if (conversation === undefined) return;
      const updated = { ...conversation };
      let changed = false;
      if (typeof patch.sessionRef === "string" && patch.sessionRef.length > 0 && updated.agentSessionRef !== patch.sessionRef) {
        updated.agentSessionRef = patch.sessionRef;
        changed = true;
      }
      if (typeof patch.model === "string" && patch.model.length > 0 && updated.resolvedModel !== patch.model) {
        updated.resolvedModel = patch.model;
        changed = true;
      }
      if (!changed) return;
      try {
        await store.putConversation(updated);
      } catch {
        notice(conversationId, "会话信息写入存储失败");
        return;
      }
      broadcast(conversationId, { kind: "status", conversation: updated });
    });
  }

  function subscribe(conversationId: string, listener: BroadcastListener): () => void {
    let set = listeners.get(conversationId);
    if (set === undefined) {
      set = new Set();
      listeners.set(conversationId, set);
    }
    set.add(listener);
    return () => {
      const current = listeners.get(conversationId);
      if (current === undefined) return;
      current.delete(listener);
      if (current.size === 0) listeners.delete(conversationId);
    };
  }

  function onTranscript(listener: TranscriptListener): () => void {
    transcriptListeners.add(listener);
    return () => {
      transcriptListeners.delete(listener);
    };
  }

  function awaitChain(conversationId: string): Promise<unknown> | undefined {
    return chains.get(conversationId);
  }

  function forget(conversationId: string): void {
    seqCounters.delete(conversationId);
    chains.delete(conversationId);
    notice(conversationId, "对话已删除", "deleted");
    listeners.delete(conversationId);
  }

  function clearListeners(): void {
    listeners.clear();
    transcriptListeners.clear();
  }

  return { broadcast, notice, delta, enqueue, emitEvent, appendImported, appendImportedInChain, applyMeta, subscribe, onTranscript, awaitChain, forget, clearListeners };
}
