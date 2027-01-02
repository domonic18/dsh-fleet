import type { EventLog } from "../event-log.js";
import type { AgentsStore, AgentKind, ConversationRecord, ConversationResult, ResolvedAgent } from "../types.js";
import type { NativeSessionSummary } from "./claude-jsonl.js";
import { createClaudeNativeProvider } from "./claude-provider.js";
import type { NativeImportData, NativeSourceProvider } from "./provider.js";

const MAX_LIST_ITEMS = 50;

export interface NativeSessionService {
  list(workspaceId: string): Promise<NativeSessionSummary[]>;
  importSession(input: { workspaceId: string; sessionId: string }): Promise<ConversationResult>;
  sync(conversationId: string): Promise<void>;
  dispose(): void;
}

export interface NativeServiceDeps {
  store: AgentsStore;
  log: EventLog;
  resolveAgent(agentId: string): ResolvedAgent | undefined;
  iso(): string;
  newId(): string;
  env?: NodeJS.ProcessEnv;
  home?: string;
  // 测试/多源扩展注入点；缺省用 Claude 原生历史 provider（env/home 传给默认 provider）
  provider?: NativeSourceProvider;
}


export function createNativeSessionService(deps: NativeServiceDeps): NativeSessionService {
  const { store, log } = deps;
  const provider = deps.provider ?? createClaudeNativeProvider({ ...(deps.env !== undefined ? { env: deps.env } : {}), ...(deps.home !== undefined ? { home: deps.home } : {}) });
  const importing = new Set<string>();
  const syncing = new Set<string>();
  const inFlight = new Map<string, Promise<ConversationResult>>();

  // fleet 自己在 --resume 里跑完一个回合也会写同一个原生文件：turn-end 时把水位推到当前位置跳过自己写的内容
  const unsubscribe = log.onTranscript((conversationId, record) => {
    if (record.event.type !== "turn-end" || importing.has(conversationId)) return;
    if (store.getConversation(conversationId)?.nativeSource === undefined) return;
    void log
      .enqueue(conversationId, async () => {
        const current = store.getConversation(conversationId);
        if (current === undefined || current.nativeSource === undefined) return;
        const nextMeta = provider.advanceOwnTurnOffset(current.nativeSource);
        if (nextMeta === undefined) return;
        try {
          await store.putConversation({ ...current, nativeSource: nextMeta });
        } catch {
          /* 文件暂时不可读时保持原水位，下次靠 uuid 环防重 */
        }
      })
      .catch(() => undefined);
  });

  async function list(workspaceId: string): Promise<NativeSessionSummary[]> {
    const workspace = store.getWorkspace(workspaceId);
    if (workspace === undefined) return [];
    const managed = new Set(
      store
        .listConversations()
        .filter((item) => item.workspaceId === workspaceId && item.deletedAt === undefined && item.agentSessionRef !== undefined)
        .map((item) => item.agentSessionRef as string),
    );
    return (await provider.scan(workspace.path)).filter((item) => !managed.has(item.sessionId)).slice(0, MAX_LIST_ITEMS);
  }

  function resolveNativeAgentId(kind: AgentKind): string {
    if (deps.resolveAgent(kind) !== undefined) return kind;
    const existing = store.listConversations().find((item) => item.kind === kind);
    return existing?.agentId ?? kind;
  }

  async function importInitial(conversationId: string, workspaceId: string, sessionId: string, data: NativeImportData): Promise<ConversationResult> {
    const record: ConversationRecord = {
      id: conversationId,
      workspaceId,
      agentId: resolveNativeAgentId(provider.agentKind),
      kind: provider.agentKind,
      title: data.title,
      createdAt: data.createdAt,
      updatedAt: data.updatedAt,
      status: "idle",
      agentSessionRef: sessionId,
      lastSeenAt: data.updatedAt,
      ...(data.preview !== undefined && data.preview.length > 0 ? { preview: data.preview } : {}),
      nativeSource: data.nextMeta,
    };
    importing.add(conversationId);
    try {
      await log.appendImported(conversationId, data.events, () => record);
    } finally {
      importing.delete(conversationId);
    }
    const saved = store.getConversation(conversationId);
    return saved === undefined ? { ok: false, error: "对话记录写入失败" } : { ok: true, conversation: saved };
  }

  async function sync(conversationId: string): Promise<void> {
    if (syncing.has(conversationId)) return;
    const early = store.getConversation(conversationId);
    if (early?.nativeSource === undefined) return;
    syncing.add(conversationId);
    try {
      await log.enqueue(conversationId, async () => {
        const current = store.getConversation(conversationId);
        const meta = current?.nativeSource;
        if (current === undefined || meta === undefined || current.status !== "idle") return;
        if (!provider.isAllowedPath(meta.path)) return;
        const delta = await provider.readDelta(meta, deps.iso());
        if (delta === undefined) return;
        const nextUpdatedAt =
          delta.lastEventAt !== undefined && delta.events.length > 0 && delta.lastEventAt > current.updatedAt ? delta.lastEventAt : current.updatedAt;
        importing.add(conversationId);
        try {
          await log.appendImportedInChain(conversationId, delta.events, () => ({
            ...current,
            nativeSource: delta.nextMeta,
            updatedAt: nextUpdatedAt,
            ...(delta.preview !== undefined && delta.preview.length > 0 ? { preview: delta.preview } : {}),
          }));
        } finally {
          importing.delete(conversationId);
        }
      });
    } finally {
      syncing.delete(conversationId);
    }
  }

  function importSession(input: { workspaceId: string; sessionId: string }): Promise<ConversationResult> {
    if (!provider.isValidSessionId(input.sessionId)) return Promise.resolve({ ok: false, error: "sessionId 不合法" });
    const key = `${input.workspaceId}:${input.sessionId}`;
    const running = inFlight.get(key);
    if (running !== undefined) return running;
    const task = runImport(input).finally(() => {
      inFlight.delete(key);
    });
    inFlight.set(key, task);
    return task;
  }

  async function runImport(input: { workspaceId: string; sessionId: string }): Promise<ConversationResult> {
    const workspace = store.getWorkspace(input.workspaceId);
    if (workspace === undefined) return { ok: false, error: "工作区不存在", notFound: true };
    const existing = store
      .listConversations()
      .find((item) => item.workspaceId === input.workspaceId && item.deletedAt === undefined && item.agentSessionRef === input.sessionId);
    if (existing !== undefined) {
      await sync(existing.id);
      const current = store.getConversation(existing.id);
      return current === undefined ? { ok: false, error: "对话不存在", notFound: true } : { ok: true, conversation: current };
    }
    const file = provider.locate(workspace.path, input.sessionId);
    if (file === undefined) return { ok: false, error: `未找到该 ${provider.label} 历史会话`, notFound: true };
    const data = await provider.readInitial({ path: file, sessionId: input.sessionId, fallbackAt: deps.iso() });
    return importInitial(deps.newId(), input.workspaceId, input.sessionId, data);
  }

  function dispose(): void {
    unsubscribe();
    inFlight.clear();
  }

  return { list, importSession, sync, dispose };
}
