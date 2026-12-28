import type { EventLog } from "./event-log.js";
import type {
  AgentsStore,
  ConfigureConversationInput,
  ConversationRecord,
  ConversationResult,
  CreateConversationInput,
  MutationResult,
  ResolvedAgent,
} from "./types.js";

const MAX_MODEL = 120;
const MAX_TITLE = 200;

interface ParsedValue {
  skip?: boolean;
  value?: string;
  error?: string;
}

export function parseModel(model: string | undefined): ParsedValue {
  if (model === undefined) return { skip: true };
  const trimmed = model.trim();
  if (trimmed.length > MAX_MODEL) return { error: "模型名过长" };
  return { value: trimmed };
}

export function parsePermissionMode(resolved: ResolvedAgent, permissionMode: string | undefined): ParsedValue {
  if (permissionMode === undefined) return { skip: true };
  if (permissionMode === "") return { value: "" };
  if (!resolved.item.permissionModes.includes(permissionMode)) return { error: "无效的权限模式" };
  return { value: permissionMode };
}

export interface ConversationCrudDeps {
  store: AgentsStore;
  log: EventLog;
  resolveAgent(agentId: string): ResolvedAgent | undefined;
  iso(): string;
  newId(): string;
  killRuntime(conversationId: string): void;
  pendingPrompts: Set<string>;
  clearAttachments(conversationId: string): Promise<void>;
}

export interface ConversationCrud {
  listConversations(workspaceId?: string): ConversationRecord[];
  createConversation(input: CreateConversationInput): Promise<ConversationResult>;
  configureConversation(conversationId: string, input?: ConfigureConversationInput): Promise<ConversationResult>;
  renameConversation(conversationId: string, title: string): Promise<ConversationResult>;
  pinConversation(conversationId: string, pinned: boolean): Promise<ConversationResult>;
  deleteConversation(conversationId: string): Promise<MutationResult>;
}

export function createConversationCrud(deps: ConversationCrudDeps): ConversationCrud {
  const { store, log, resolveAgent, iso, newId, killRuntime, pendingPrompts, clearAttachments } = deps;

  function listConversations(workspaceId?: string): ConversationRecord[] {
    return store
      .listConversations()
      .filter((record) => workspaceId === undefined || record.workspaceId === workspaceId)
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  }

  async function createConversation(input: CreateConversationInput): Promise<ConversationResult> {
    const workspace = store.getWorkspace(input.workspaceId);
    if (workspace === undefined) return { ok: false, error: "工作区不存在", notFound: true };
    const resolved = resolveAgent(input.agentId);
    if (resolved === undefined) return { ok: false, error: "Agent 不存在" };
    if (!resolved.item.available) return { ok: false, error: `Agent ${resolved.item.label} 在本机不可用` };
    const model = parseModel(input.model);
    if (model.error !== undefined) return { ok: false, error: model.error };
    const permissionMode = parsePermissionMode(resolved, input.permissionMode);
    if (permissionMode.error !== undefined) return { ok: false, error: permissionMode.error };
    const at = iso();
    const record: ConversationRecord = {
      id: newId(),
      workspaceId: workspace.id,
      agentId: resolved.item.id,
      kind: resolved.item.kind,
      title: "",
      createdAt: at,
      updatedAt: at,
      status: "idle",
    };
    if (model.value) record.model = model.value;
    if (permissionMode.value) record.permissionMode = permissionMode.value;
    try {
      await store.putConversation(record);
    } catch {
      return { ok: false, error: "对话写入失败" };
    }
    return { ok: true, conversation: record };
  }

  async function updateConversation(
    conversationId: string,
    updated: ConversationRecord,
    errorText: string,
  ): Promise<ConversationResult> {
    try {
      await store.putConversation(updated);
    } catch {
      return { ok: false, error: errorText };
    }
    log.broadcast(conversationId, { kind: "status", conversation: updated });
    return { ok: true, conversation: updated };
  }

  async function configureConversation(
    conversationId: string,
    input: ConfigureConversationInput = {},
  ): Promise<ConversationResult> {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    if (conversation.status === "running" || pendingPrompts.has(conversationId)) {
      return { ok: false, error: "对话运行中，暂不能修改配置", conflict: true };
    }
    const resolved = resolveAgent(conversation.agentId);
    if (resolved === undefined) return { ok: false, error: "Agent 不存在" };
    const model = parseModel(input.model);
    if (model.error !== undefined) return { ok: false, error: model.error };
    const permissionMode = parsePermissionMode(resolved, input.permissionMode);
    if (permissionMode.error !== undefined) return { ok: false, error: permissionMode.error };
    const updated = { ...conversation, updatedAt: iso() };
    if (!model.skip) {
      if (model.value) updated.model = model.value;
      else delete updated.model;
    }
    if (!permissionMode.skip) {
      if (permissionMode.value) updated.permissionMode = permissionMode.value;
      else delete updated.permissionMode;
    }
    const result = await updateConversation(conversationId, updated, "对话配置写入失败");
    if (result.ok) killRuntime(conversationId);
    return result;
  }

  async function renameConversation(conversationId: string, title: string): Promise<ConversationResult> {
    const trimmed = title.trim();
    if (trimmed.length === 0 || trimmed.length > MAX_TITLE) return { ok: false, error: "标题须为 1-200 字符" };
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    const updated = { ...conversation, title: trimmed, updatedAt: iso() };
    return updateConversation(conversationId, updated, "对话写入失败");
  }

  // 置顶不 bump updatedAt（防会话跳「今天」组），也不杀进程：运行中允许置顶
  async function pinConversation(conversationId: string, pinned: boolean): Promise<ConversationResult> {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    const updated = { ...conversation };
    if (pinned) updated.pinned = true;
    else delete updated.pinned;
    return updateConversation(conversationId, updated, "对话写入失败");
  }

  async function deleteConversation(conversationId: string): Promise<MutationResult> {
    const conversation = store.getConversation(conversationId);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    killRuntime(conversationId);
    const chain = log.awaitChain(conversationId);
    if (chain !== undefined) await chain;
    try {
      await store.removeEvents(conversationId);
      await store.removeConversation(conversationId);
    } catch {
      return { ok: false, error: "对话删除失败" };
    }
    await clearAttachments(conversationId);
    log.forget(conversationId);
    return { ok: true };
  }

  return {
    listConversations,
    createConversation,
    configureConversation,
    renameConversation,
    pinConversation,
    deleteConversation,
  };
}
