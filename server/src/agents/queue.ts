import type { AttachmentStore, PromptRequest } from "./attachments.js";
import type { EventLog } from "./event-log.js";
import { parsePromptRequest, resolvePromptTarget } from "./prompt-runner.js";
import type { PromptRunner } from "./prompt-runner.js";
import type {
  AgentsStore,
  ConversationRecord,
  MutationResult,
  QueuedPrompt,
  ResolvedAgent,
  TurnStatus,
} from "./types.js";

export const MAX_QUEUE = 20;

// 出处随消息一路带到落库：直通与排队都原样传，排队消息续跑时来源不丢
function withOrigin(input: PromptRequest): Pick<PromptRequest, "origin" | "originDetail"> {
  return {
    ...(input.origin === undefined ? {} : { origin: input.origin }),
    ...(input.originDetail === undefined ? {} : { originDetail: input.originDetail }),
  };
}

export function withQueued(record: ConversationRecord, queued: readonly QueuedPrompt[]): ConversationRecord {
  const next = { ...record };
  if (queued.length > 0) next.queued = [...queued];
  else delete next.queued;
  return next;
}

export interface PromptQueueDeps {
  store: AgentsStore;
  log: EventLog;
  attachments: AttachmentStore;
  resolveAgent(agentId: string): ResolvedAgent | undefined;
  pendingPrompts: Set<string>;
  runDirect: PromptRunner;
  maxQueue?: number;
}

export interface PromptQueue {
  prompt(conversationId: string, input: PromptRequest): Promise<MutationResult>;
  clear(conversationId: string): Promise<MutationResult>;
  handleTurnEnd(conversationId: string, status: TurnStatus): void;
}

async function checkAttachments(attachments: AttachmentStore, conversationId: string, ids: readonly string[]): Promise<string | undefined> {
  for (const id of new Set(ids)) {
    if ((await attachments.resolve(conversationId, id)) === undefined) return "附件不存在或已移除";
  }
  return undefined;
}

export function createPromptQueue(deps: PromptQueueDeps): PromptQueue {
  const { store, log, attachments, resolveAgent, pendingPrompts, runDirect } = deps;
  const maxQueue = deps.maxQueue ?? MAX_QUEUE;

  function scheduleDrain(conversationId: string, status: TurnStatus): void {
    void log.enqueue(conversationId, () => drain(conversationId, status));
  }

  function write(conversation: ConversationRecord, queued: readonly QueuedPrompt[]): Promise<boolean> {
    const updated = withQueued(conversation, queued);
    return store.putConversation(updated).then(
      () => {
        log.broadcast(conversation.id, { kind: "status", conversation: updated });
        return true;
      },
      () => false,
    );
  }

  async function prompt(conversationId: string, input: PromptRequest): Promise<MutationResult> {
    const parsed = parsePromptRequest(input);
    if (!parsed.ok) return { ok: false, error: parsed.error };
    if (store.getConversation(conversationId) === undefined) return { ok: false, error: "对话不存在", notFound: true };
    // 直通/排队判定与记录写入全在事件链内串行，避免与并发入队/回合收尾互相覆盖记录
    return log.enqueue(conversationId, async (): Promise<MutationResult> => {
      const conversation = store.getConversation(conversationId);
      if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
      const busy = conversation.status === "running" || pendingPrompts.has(conversationId);
      const hasQueued = (conversation.queued?.length ?? 0) > 0;
      if (!busy && !hasQueued) {
        return runDirect(conversationId, { text: parsed.text, attachmentIds: parsed.attachmentIds, ...withOrigin(input) });
      }
      const target = resolvePromptTarget({ store, resolveAgent }, conversation, parsed.attachmentIds);
      if (!target.ok) return target;
      const missing = await checkAttachments(attachments, conversationId, parsed.attachmentIds);
      if (missing !== undefined) return { ok: false, error: missing };
      const queued = [...(conversation.queued ?? []), { text: parsed.text, attachmentIds: parsed.attachmentIds, ...withOrigin(input) }];
      if (queued.length > maxQueue) return { ok: false, error: `排队消息已达上限（${maxQueue} 条）` };
      if (!(await write(conversation, queued))) return { ok: false, error: "排队消息写入失败" };
      return { ok: true, queued: true };
    });
  }

  function clear(conversationId: string): Promise<MutationResult> {
    const task = async (): Promise<MutationResult> => {
      const conversation = store.getConversation(conversationId);
      if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
      const queued = conversation.queued ?? [];
      if (queued.length === 0) return { ok: true, cleared: 0 };
      if (!(await write(conversation, []))) return { ok: false, error: "排队消息写入失败" };
      return { ok: true, cleared: queued.length };
    };
    return log.enqueue(conversationId, task);
  }

  // 回合收尾后的续跑/清空都跑在事件链任务里：与 clear/删除/下一次入队天然串行
  async function drain(conversationId: string, status: TurnStatus): Promise<void> {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return;
    const queued = conversation.queued ?? [];
    if (queued.length === 0) return;
    if (status === "cancelled") {
      if (!(await write(conversation, []))) return;
      log.notice(conversationId, `已取消 ${queued.length} 条排队消息`);
      return;
    }
    if (conversation.status === "running" || pendingPrompts.has(conversationId)) return;
    let rest = [...queued];
    while (rest.length > 0) {
      const head = rest[0];
      if (head === undefined) break;
      rest = rest.slice(1);
      const latest = store.getConversation(conversationId);
      if (latest === undefined) return;
      if (!(await write(latest, rest))) {
        log.notice(conversationId, "排队消息写入失败");
        return;
      }
      const result = await runDirect(conversationId, head);
      if (result.ok) return;
      if (result.conflict === true) {
        // 直通发送在途：消息放回队首，等那回合收尾再来
        const current = store.getConversation(conversationId);
        if (current === undefined) return;
        await write(current, [head, ...(current.queued ?? [])]);
        return;
      }
      log.notice(conversationId, `排队消息发送失败：${result.error}`);
    }
  }

  function handleTurnEnd(conversationId: string, status: TurnStatus): void {
    scheduleDrain(conversationId, status);
  }

  return { prompt, clear, handleTurnEnd };
}
