import type { AttachmentStore, PromptRequest } from "./attachments.js";
import { ATTACHMENT_LIMITS, resolveAttachments } from "./attachments.js";
import type { EventLog } from "./event-log.js";
import { kindSpec } from "./kinds.js";
import { firstLine } from "./text.js";
import type {
  AgentsStore,
  AgentEntry,
  ConversationRecord,
  MutationResult,
  Result,
  Protocol,
  ResolvedAgent,
  WorkspaceRecord,
} from "./types.js";

export const MAX_PROMPT = 20000;

type ParsedPrompt = Result<{ text: string; attachmentIds: string[] }>;

export function parsePromptRequest(input: PromptRequest): ParsedPrompt {
  const text = input.text.trim();
  const attachmentIds = input.attachmentIds ?? [];
  if (text.length === 0 && attachmentIds.length === 0) return { ok: false, error: "消息不能为空" };
  if (text.length > MAX_PROMPT) return { ok: false, error: "消息过长" };
  if (attachmentIds.length > ATTACHMENT_LIMITS.perMessage) {
    return { ok: false, error: `每条消息最多 ${ATTACHMENT_LIMITS.perMessage} 个附件` };
  }
  return { ok: true, text, attachmentIds };
}

// Agent 默认模型/权限只在发消息时生效：只传给驱动，不写回对话记录
export function effectiveConversation(conversation: ConversationRecord, entry: AgentEntry): ConversationRecord {
  const effective = { ...conversation };
  if (effective.model === undefined && entry.defaultModel !== undefined) effective.model = entry.defaultModel;
  if (effective.permissionMode === undefined && entry.defaultPermissionMode !== undefined) {
    effective.permissionMode = entry.defaultPermissionMode;
  }
  if (effective.effort === undefined && entry.defaultEffort !== undefined) effective.effort = entry.defaultEffort;
  return effective;
}

// 进程指纹：条目或生效配置变了就重建；agentSessionRef 首回合后才会写入，不算
export function runtimeKey(entry: AgentEntry, conversation: ConversationRecord): string {
  return JSON.stringify([
    entry.kind,
    entry.command,
    entry.args,
    conversation.model ?? "",
    conversation.permissionMode ?? "",
    conversation.effort ?? "",
  ]);
}

export interface PromptTargetDeps {
  store: AgentsStore;
  resolveAgent(agentId: string): ResolvedAgent | undefined;
}

export interface PromptTarget {
  workspace: WorkspaceRecord;
  resolved: ResolvedAgent;
}

export function resolvePromptTarget(
  deps: PromptTargetDeps,
  conversation: ConversationRecord,
  attachmentIds: readonly string[],
): Result<PromptTarget> {
  const workspace = deps.store.getWorkspace(conversation.workspaceId);
  if (workspace === undefined) return { ok: false, error: "工作区不存在" };
  const resolved = deps.resolveAgent(conversation.agentId);
  if (resolved === undefined) return { ok: false, error: "Agent 不存在" };
  if (!resolved.item.available) return { ok: false, error: `Agent ${resolved.item.label} 在本机不可用` };
  if (attachmentIds.length > 0) {
    const spec = kindSpec(resolved.entry.kind);
    if (!spec.attachments) return { ok: false, error: `${spec.label} 暂不支持附件` };
  }
  return { ok: true, workspace, resolved };
}

export interface PromptRunnerDeps extends PromptTargetDeps {
  attachments: AttachmentStore;
  log: EventLog;
  iso(): string;
  pendingPrompts: Set<string>;
  // 起回合前备好进程（按指纹复用/重建），返回可发送的协议
  prepareProtocol(conversation: ConversationRecord, workspace: WorkspaceRecord, entry: AgentEntry): Protocol | undefined;
}

export type PromptRunner = (conversationId: string, input: PromptRequest) => Promise<MutationResult>;

// 直通发送：不处理排队（编排在 queue.ts），翻 running 并落 user-message / turn-start
export function createPromptRunner(deps: PromptRunnerDeps): PromptRunner {
  const { store, attachments, log, iso, pendingPrompts, resolveAgent } = deps;
  return async function runDirect(conversationId: string, input: PromptRequest): Promise<MutationResult> {
    const parsed = parsePromptRequest(input);
    if (!parsed.ok) return { ok: false, error: parsed.error };
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    if (conversation.status === "running" || pendingPrompts.has(conversationId)) {
      return { ok: false, error: "当前对话正在运行，请等待或取消", conflict: true };
    }
    const target = resolvePromptTarget({ store, resolveAgent }, conversation, parsed.attachmentIds);
    if (!target.ok) return target;
    pendingPrompts.add(conversationId);
    try {
      // 先解析附件再翻 running：附件缺失时直接报错，不留一个没有回合的 running 状态
      const attached = await resolveAttachments(attachments, conversationId, parsed.attachmentIds);
      if (!Array.isArray(attached)) return { ok: false, error: attached.error };
      const updated: ConversationRecord = { ...conversation, status: "running", updatedAt: iso() };
      if (updated.title === "") updated.title = firstLine(parsed.text, 60) || "新对话";
      try {
        await store.putConversation(updated);
      } catch {
        return { ok: false, error: "对话状态写入失败" };
      }
      log.broadcast(conversationId, { kind: "status", conversation: updated });
      // 事件只落元数据；path/data 不进转录，回放时经 attachment 路由按 id 取
      void log.emitEvent(conversationId, {
        type: "user-message",
        text: parsed.text,
        origin: input.origin ?? "web",
        ...(input.originDetail === undefined ? {} : { originDetail: input.originDetail }),
        ...(attached.length > 0 ? { attachments: attached.map(({ id, name, kind, mimeType, size }) => ({ id, name, kind, mimeType, size })) } : {}),
      });
      void log.emitEvent(conversationId, { type: "turn-start" });
      const protocol = deps.prepareProtocol(updated, target.workspace, target.resolved.entry);
      protocol?.prompt({ text: parsed.text, attachments: attached });
      return { ok: true };
    } finally {
      pendingPrompts.delete(conversationId);
    }
  };
}
