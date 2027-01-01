import { statSync } from "node:fs";
import { homedir } from "node:os";
import type { EventLog } from "../event-log.js";
import type { AgentsStore, ConversationRecord, ConversationResult, NativeSourceMeta, ResolvedAgent } from "../types.js";
import { NATIVE_UUID_RING_MAX } from "../types/conversation.js";
import type { MappedEvent, NativeSessionSummary } from "./claude-jsonl.js";
import { SESSION_ID_RE, createTitleTracker, mapClaudeLines, previewFromEvents, trimMappedEvents } from "./claude-jsonl.js";
import type { FoundNativeSession } from "./claude-fs.js";
import { claudeProjectRoots, findWorkspaceSessionFile, isPathUnderRoots, readCompleteLinesFrom, scanWorkspaceSessions, streamCompleteLines } from "./claude-fs.js";
import { firstLine } from "../text.js";

const MAX_LIST_ITEMS = 50;
const MAX_INITIAL_EVENTS = 1500;
const MAX_SYNC_BYTES = 4 * 1024 * 1024;
const STREAM_CHUNK_BYTES = 4 * 1024 * 1024;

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
}

function mergeUuids(previous: readonly string[], next: readonly string[]): string[] {
  const merged: string[] = [];
  const seen = new Set<string>();
  for (const id of [...previous, ...next]) {
    if (seen.has(id)) continue;
    seen.add(id);
    merged.push(id);
  }
  return merged.slice(-NATIVE_UUID_RING_MAX);
}

function nativeSummary(found: FoundNativeSession): NativeSessionSummary {
  return { sessionId: found.sessionId, title: found.title, preview: found.preview, updatedAt: found.updatedAt };
}

export function createNativeSessionService(deps: NativeServiceDeps): NativeSessionService {
  const { store, log } = deps;
  const roots = (): string[] => claudeProjectRoots(deps.env ?? process.env, deps.home ?? homedir());
  const importing = new Set<string>();
  const syncing = new Set<string>();
  const inFlight = new Map<string, Promise<ConversationResult>>();

  // fleet 自己在 --resume 里跑完一个回合也会写同一个原生 JSONL：turn-end 时把水位推到当前文件末尾跳过自己写的内容
  const unsubscribe = log.onTranscript((conversationId, record) => {
    if (record.event.type !== "turn-end" || importing.has(conversationId)) return;
    if (store.getConversation(conversationId)?.nativeSource === undefined) return;
    void log
      .enqueue(conversationId, async () => {
        const current = store.getConversation(conversationId);
        const meta = current?.nativeSource;
        if (current === undefined || meta === undefined) return;
        try {
          const size = statSync(meta.path).size;
          if (size <= meta.offset) return;
          await store.putConversation({ ...current, nativeSource: { ...meta, offset: size, openTurn: false, openTools: [] } });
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
    return scanWorkspaceSessions(roots(), workspace.path)
      .filter((item) => !managed.has(item.sessionId))
      .slice(0, MAX_LIST_ITEMS)
      .map(nativeSummary);
  }

  function resolveClaudeAgentId(): string {
    if (deps.resolveAgent("claude-code") !== undefined) return "claude-code";
    const existing = store.listConversations().find((item) => item.kind === "claude-code");
    return existing?.agentId ?? "claude-code";
  }

  async function importInitial(conversationId: string, workspaceId: string, sessionId: string, file: string): Promise<ConversationResult> {
    const fallbackAt = deps.iso();
    const tracker = createTitleTracker();
    let cursor = { openTurn: false, openTools: new Set<string>() };
    const groups: MappedEvent[][] = [];
    let currentGroup: MappedEvent[] = [];
    let keptCount = 0;
    let droppedTurns = 0;
    let ringUuids: string[] = [];
    let lastIso = fallbackAt;

    const endGroup = (): void => {
      if (currentGroup.length === 0) return;
      groups.push(currentGroup);
      keptCount += currentGroup.length;
      currentGroup = [];
    };
    const prune = (): void => {
      while (groups.length > 1 && keptCount - (groups[0]?.length ?? 0) >= MAX_INITIAL_EVENTS * 2) {
        const removed = groups.shift();
        if (removed === undefined) break;
        keptCount -= removed.length;
        droppedTurns += 1;
      }
    };

    const consumedOffset = await streamCompleteLines(file, STREAM_CHUNK_BYTES, (lines) => {
      const slice = mapClaudeLines(lines, { cursor, fallbackAt, closeTail: false, tracker });
      cursor = slice.cursor;
      ringUuids = mergeUuids(ringUuids, slice.uuids);
      lastIso = slice.lastAt ?? lastIso;
      for (const item of slice.events) {
        if (item.event.type === "user-message" && currentGroup.length > 0) endGroup();
        currentGroup.push(item);
      }
      prune();
    });
    currentGroup.push(...mapClaudeLines([], { cursor, fallbackAt: lastIso, closeTail: true }).events);
    endGroup();
    const all = groups.flat();
    const trimmed = trimMappedEvents(all, MAX_INITIAL_EVENTS);
    const kept = trimmed.kept;
    const truncated = droppedTurns > 0 || trimmed.dropped;
    const firstKeptAt = kept[0]?.at ?? lastIso;
    const items: { at: string; event: MappedEvent["event"] }[] = [];
    if (truncated) {
      items.push({
        at: firstKeptAt,
        event: { type: "item-start", itemId: "native-import-trim", kind: "notice", status: "done", text: "已导入该会话最近部分，更早的历史未导入" },
      });
    }
    items.push(...kept.map((item) => ({ at: item.at, event: item.event })));

    const preview = previewFromEvents(kept, "");
    const createdAt = kept[0]?.at ?? lastIso;
    const updatedAt = kept[kept.length - 1]?.at ?? lastIso;
    const record: ConversationRecord = {
      id: conversationId,
      workspaceId,
      agentId: resolveClaudeAgentId(),
      kind: "claude-code",
      title: firstLine(tracker.title() ?? "Claude 会话", 80),
      createdAt,
      updatedAt,
      status: "idle",
      agentSessionRef: sessionId,
      lastSeenAt: updatedAt,
      ...(preview.length > 0 ? { preview } : {}),
      nativeSource: { path: file, offset: consumedOffset, uuids: ringUuids, openTurn: false, openTools: [] },
    };
    importing.add(conversationId);
    try {
      await log.appendImported(conversationId, items, () => record);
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
        if (!isPathUnderRoots(meta.path, roots())) return;
        const { lines, nextOffset } = readCompleteLinesFrom(meta.path, meta.offset, MAX_SYNC_BYTES);
        if (lines.length === 0 && nextOffset === meta.offset) return;
        const slice = mapClaudeLines(lines, {
          cursor: { openTurn: meta.openTurn ?? false, openTools: new Set(meta.openTools ?? []) },
          skipUuids: new Set(meta.uuids),
          fallbackAt: deps.iso(),
          closeTail: false,
        });
        const nextMeta: NativeSourceMeta = {
          ...meta,
          offset: nextOffset,
          uuids: mergeUuids(meta.uuids, slice.uuids),
          openTurn: slice.cursor.openTurn,
          openTools: [...slice.cursor.openTools],
        };
        const preview = slice.events.length > 0 ? previewFromEvents(slice.events, current.preview ?? "") : current.preview;
        const nextUpdatedAt = slice.lastAt !== undefined && slice.events.length > 0 && slice.lastAt > current.updatedAt ? slice.lastAt : current.updatedAt;
        importing.add(conversationId);
        try {
          await log.appendImportedInChain(conversationId, slice.events, () => ({
            ...current,
            nativeSource: nextMeta,
            updatedAt: nextUpdatedAt,
            ...(preview !== undefined && preview.length > 0 ? { preview } : {}),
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
    if (!SESSION_ID_RE.test(input.sessionId)) return Promise.resolve({ ok: false, error: "sessionId 不合法" });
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
    const file = findWorkspaceSessionFile(roots(), workspace.path, input.sessionId);
    if (file === undefined) return { ok: false, error: "未找到该 Claude 历史会话", notFound: true };
    const id = deps.newId();
    return importInitial(id, input.workspaceId, input.sessionId, file);
  }

  function dispose(): void {
    unsubscribe();
    inFlight.clear();
  }

  return { list, importSession, sync, dispose };
}
