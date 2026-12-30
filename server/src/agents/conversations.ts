import type { EventLog } from "./event-log.js";
import { MAX_MODEL } from "./limits.js";
import { withQueued } from "./queue.js";
import type {
  AgentsStore,
  ConfigureConversationInput,
  ConversationRecord,
  ConversationResult,
  CreateConversationInput,
  MutationResult,
  ResolvedAgent,
} from "./types.js";

const MAX_TITLE = 200;
const PURGE_AFTER_MS = 7 * 24 * 60 * 60 * 1000;
const STALE_EMPTY_MS = 24 * 60 * 60 * 1000;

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

export function parseEffort(resolved: ResolvedAgent, effort: string | undefined): ParsedValue {
  if (effort === undefined) return { skip: true };
  if (effort === "") return { value: "" };
  if (!resolved.item.efforts.includes(effort)) return { error: "无效的思考深度" };
  return { value: effort };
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

export interface DeleteConversationOptions {
  // 工作区级联 / 到期清理用：工作区本身不可恢复，对话直接硬删
  hard?: boolean;
}

export interface ConversationCrud {
  listConversations(workspaceId?: string): ConversationRecord[];
  createConversation(input: CreateConversationInput): Promise<ConversationResult>;
  configureConversation(conversationId: string, input?: ConfigureConversationInput): Promise<ConversationResult>;
  renameConversation(conversationId: string, title: string): Promise<ConversationResult>;
  pinConversation(conversationId: string, pinned: boolean): Promise<ConversationResult>;
  deleteConversation(conversationId: string, options?: DeleteConversationOptions): Promise<MutationResult>;
  restoreConversation(conversationId: string): Promise<ConversationResult>;
  markSeen(conversationId: string): Promise<ConversationResult>;
  purgeExpired(maxAgeMs?: number): Promise<number>;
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
    const effort = parseEffort(resolved, input.effort);
    if (effort.error !== undefined) return { ok: false, error: effort.error };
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
      lastSeenAt: at,
    };
    if (model.value) record.model = model.value;
    if (permissionMode.value) record.permissionMode = permissionMode.value;
    if (effort.value) record.effort = effort.value;
    return persist(record.id, record, "对话写入失败");
  }

  // 记录落库后必广播 status（打开着的会话据此换掉手里的记录）；调用方负责已在事件链上或该记录尚无订阅者
  async function persist(conversationId: string, updated: ConversationRecord, errorText: string): Promise<ConversationResult> {
    try {
      await store.putConversation(updated);
    } catch {
      return { ok: false, error: errorText };
    }
    log.broadcast(conversationId, { kind: "status", conversation: updated });
    return { ok: true, conversation: updated };
  }

  // 已有记录的改动（配置 / 标题 / 置顶 / 撤销删除 / 已读）一律排进事件链、链内读-改-写：
  // 与发消息翻 running、回合收尾翻 idle 同一串行域，不会拿链外的旧快照把对方刚写的状态盖回去
  async function configureConversation(
    conversationId: string,
    input: ConfigureConversationInput = {},
  ): Promise<ConversationResult> {
    const current = store.getConversation(conversationId);
    if (current === undefined) return { ok: false, error: "对话不存在", notFound: true };
    const resolved = resolveAgent(current.agentId);
    if (resolved === undefined) return { ok: false, error: "Agent 不存在" };
    const model = parseModel(input.model);
    if (model.error !== undefined) return { ok: false, error: model.error };
    const permissionMode = parsePermissionMode(resolved, input.permissionMode);
    if (permissionMode.error !== undefined) return { ok: false, error: permissionMode.error };
    const effort = parseEffort(resolved, input.effort);
    if (effort.error !== undefined) return { ok: false, error: effort.error };
    const result = await log.enqueue(conversationId, async (): Promise<ConversationResult> => {
      const conversation = store.getConversation(conversationId);
      if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
      if (conversation.status === "running" || pendingPrompts.has(conversationId)) {
        return { ok: false, error: "对话运行中，暂不能修改配置", conflict: true };
      }
      const updated: ConversationRecord = { ...conversation, updatedAt: iso() };
      if (!model.skip) {
        if (model.value) updated.model = model.value;
        else delete updated.model;
      }
      if (!permissionMode.skip) {
        if (permissionMode.value) updated.permissionMode = permissionMode.value;
        else delete updated.permissionMode;
      }
      if (!effort.skip) {
        if (effort.value) updated.effort = effort.value;
        else delete updated.effort;
      }
      // 模型或档位换了，CLI 上次上报的实际模型就不再可信：清掉，下一回合重新上报
      if (!model.skip || !effort.skip) delete updated.resolvedModel;
      return persist(conversationId, updated, "对话配置写入失败");
    });
    if (result.ok) killRuntime(conversationId);
    return result;
  }

  async function renameConversation(conversationId: string, title: string): Promise<ConversationResult> {
    const trimmed = title.trim();
    if (trimmed.length === 0 || trimmed.length > MAX_TITLE) return { ok: false, error: "标题须为 1-200 字符" };
    return log.enqueue(conversationId, async (): Promise<ConversationResult> => {
      const conversation = store.getConversation(conversationId);
      if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
      // 重命名是用户自己的动作：bump updatedAt 的同时标已读，别给自己造一个未读点
      const at = iso();
      return persist(conversationId, { ...conversation, title: trimmed, updatedAt: at, lastSeenAt: at }, "对话写入失败");
    });
  }

  // 置顶不 bump updatedAt（防会话跳「今天」组），也不杀进程：运行中允许置顶
  async function pinConversation(conversationId: string, pinned: boolean): Promise<ConversationResult> {
    return log.enqueue(conversationId, async (): Promise<ConversationResult> => {
      const conversation = store.getConversation(conversationId);
      if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
      const updated = { ...conversation };
      if (pinned) updated.pinned = true;
      else delete updated.pinned;
      return persist(conversationId, updated, "对话写入失败");
    });
  }

  async function hardDelete(conversationId: string): Promise<void> {
    await store.removeEvents(conversationId);
    await store.removeConversation(conversationId);
    await clearAttachments(conversationId);
    log.forget(conversationId);
  }

  // 默认软删：记录标 deletedAt、事件与附件保留给撤销窗，到期由 purgeExpired 硬删；
  // 运行中的回合先补 turn-end cancelled 再删，撤销回来时间线是收尾一致的
  async function deleteConversation(conversationId: string, options: DeleteConversationOptions = {}): Promise<MutationResult> {
    const hard = options.hard === true;
    const conversation =
      store.getConversation(conversationId) ?? (hard ? store.listDeletedConversations().find((record) => record.id === conversationId) : undefined);
    if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
    // 先清排队再杀进程：否则回合收尾的 drain 会把排队消息续跑起来，删掉的对话又拉起回合
    await log.enqueue(conversationId, async () => {
      const record = store.getConversation(conversationId);
      if (record === undefined || record.queued === undefined) return;
      try {
        await store.putConversation(withQueued(record, []));
      } catch {
        /* 清不掉也无妨：删除收尾还会再写一次 */
      }
    });
    killRuntime(conversationId);
    const chain = log.awaitChain(conversationId);
    if (chain !== undefined) await chain;
    try {
      if (hard) {
        await hardDelete(conversationId);
        return { ok: true };
      }
      // 杀进程并等链收敛后再看状态：回合可能恰好自己结束了，别补第二条 turn-end
      const before = store.getConversation(conversationId);
      if (before === undefined) return { ok: true };
      if (before.status === "running") await log.emitEvent(conversationId, { type: "turn-end", status: "cancelled" });
      // 收尾会在链上排 drain：软删写入也进链串行，deletedAt 不会被链上晚到的写入抹掉
      const result = await log.enqueue(conversationId, async (): Promise<MutationResult> => {
        const latest = store.getConversation(conversationId);
        if (latest === undefined) return { ok: true };
        // 等链期间 drain 可能已续跑排队消息：链内不能 await emitEvent（死锁），直接杀进程
        if (latest.status === "running") killRuntime(conversationId);
        try {
          await store.putConversation(withQueued({ ...latest, status: "idle", deletedAt: iso() }, []));
        } catch {
          return { ok: false, error: "对话删除失败" };
        }
        return { ok: true };
      });
      if (result.ok) log.forget(conversationId);
      return result;
    } catch {
      return { ok: false, error: "对话删除失败" };
    }
  }

  async function restoreConversation(conversationId: string): Promise<ConversationResult> {
    return log.enqueue(conversationId, async (): Promise<ConversationResult> => {
      const record = store.listDeletedConversations().find((candidate) => candidate.id === conversationId);
      if (record === undefined) return { ok: false, error: "对话不存在", notFound: true };
      // 撤销删除算用户动作：bump updatedAt 让它回到列表顶部
      const updated: ConversationRecord = { ...record, updatedAt: iso() };
      delete updated.deletedAt;
      return persist(conversationId, updated, "对话写入失败");
    });
  }

  // 已读 = 记下当前 updatedAt（不取 now：并发回合收尾的 updatedAt 比快照新，取 now 会把它误标已读）。
  // 走事件链串行，不覆盖链上并发写入的 meta/状态；不广播、不 bump updatedAt（会改列表排序）
  function markSeen(conversationId: string): Promise<ConversationResult> {
    return log.enqueue(conversationId, async (): Promise<ConversationResult> => {
      const conversation = store.getConversation(conversationId);
      if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
      if (conversation.lastSeenAt !== undefined && conversation.lastSeenAt >= conversation.updatedAt) {
        return { ok: true, conversation };
      }
      const updated = { ...conversation, lastSeenAt: conversation.updatedAt };
      try {
        await store.putConversation(updated);
      } catch {
        return { ok: false, error: "对话写入失败" };
      }
      return { ok: true, conversation: updated };
    });
  }

  // 启动与每日巡检：软删满 maxAgeMs 的硬删；新建后放弃的空对话（无标题、空闲、未置顶）超过一天也清掉
  async function purgeExpired(maxAgeMs = PURGE_AFTER_MS): Promise<number> {
    let purged = 0;
    const now = Date.parse(iso());
    const deletedBefore = new Date(now - maxAgeMs).toISOString();
    for (const record of store.listDeletedConversations()) {
      if (record.deletedAt === undefined || record.deletedAt > deletedBefore) continue;
      if ((await deleteConversation(record.id, { hard: true })).ok) purged += 1;
    }
    const emptyBefore = new Date(now - STALE_EMPTY_MS).toISOString();
    for (const record of store.listConversations()) {
      if (record.title !== "" || record.status !== "idle" || record.pinned === true || record.createdAt > emptyBefore) continue;
      if ((await deleteConversation(record.id, { hard: true })).ok) purged += 1;
    }
    return purged;
  }

  return {
    listConversations,
    createConversation,
    configureConversation,
    renameConversation,
    pinConversation,
    deleteConversation,
    restoreConversation,
    markSeen,
    purgeExpired,
  };
}
