import { statSync } from "node:fs";
import { homedir } from "node:os";
import type { NativeSourceMeta } from "../types.js";
import { NATIVE_UUID_RING_MAX } from "../types/conversation.js";
import { firstLine } from "../text.js";
import type { HistoryCursor, MappedEvent } from "./claude-jsonl.js";
import { SESSION_ID_RE, closeHistoryCursor, createTitleTracker, mapClaudeLines, previewFromEvents, trimMappedEvents } from "./claude-jsonl.js";
import { claudeProjectRoots, findWorkspaceSessionFile, isPathUnderRoots, readCompleteLinesFrom, scanWorkspaceSessions, streamCompleteLines } from "./claude-fs.js";
import type { NativeDeltaData, NativeImportData, NativeSourceProvider } from "./provider.js";

const MAX_INITIAL_EVENTS = 1500;
const MAX_SYNC_BYTES = 4 * 1024 * 1024;
const STREAM_CHUNK_BYTES = 4 * 1024 * 1024;

export function mergeNativeUuids(previous: readonly string[], next: readonly string[]): string[] {
  const merged: string[] = [];
  const seen = new Set<string>();
  for (const id of [...previous, ...next]) {
    if (seen.has(id)) continue;
    seen.add(id);
    merged.push(id);
  }
  return merged.slice(-NATIVE_UUID_RING_MAX);
}

export function createClaudeNativeProvider(options: { env?: NodeJS.ProcessEnv; home?: string } = {}): NativeSourceProvider {
  const roots = (): string[] => claudeProjectRoots(options.env ?? process.env, options.home ?? homedir());

  async function readInitial(input: { path: string; sessionId: string; fallbackAt: string }): Promise<NativeImportData> {
    const { path: file, fallbackAt } = input;
    const tracker = createTitleTracker();
    let cursor: HistoryCursor = { openTurn: false, openTools: new Set<string>() };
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
      const slice = mapClaudeLines(lines, { cursor, fallbackAt, tracker });
      cursor = slice.cursor;
      ringUuids = mergeNativeUuids(ringUuids, slice.uuids);
      lastIso = slice.lastAt ?? lastIso;
      for (const item of slice.events) {
        if (item.event.type === "user-message" && currentGroup.length > 0) endGroup();
        currentGroup.push(item);
      }
      prune();
    });
    currentGroup.push(...closeHistoryCursor(cursor, lastIso));
    endGroup();
    const trimmed = trimMappedEvents(groups.flat(), MAX_INITIAL_EVENTS);
    const kept = trimmed.kept;
    const truncated = droppedTurns > 0 || trimmed.dropped;
    const firstKeptAt = kept[0]?.at ?? lastIso;
    const events: { at: string; event: NativeImportData["events"][number]["event"] }[] = [];
    if (truncated) {
      events.push({
        at: firstKeptAt,
        event: { type: "item-start", itemId: "native-import-trim", kind: "notice", status: "done", text: "已导入该会话最近部分，更早的历史未导入" },
      });
    }
    events.push(...kept.map((item) => ({ at: item.at, event: item.event })));

    const preview = previewFromEvents(kept, "");
    return {
      events,
      title: firstLine(tracker.title() ?? "Claude 会话", 80),
      createdAt: kept[0]?.at ?? lastIso,
      updatedAt: kept[kept.length - 1]?.at ?? lastIso,
      ...(preview.length > 0 ? { preview } : {}),
      nextMeta: { path: file, offset: consumedOffset, uuids: ringUuids, openTurn: false, openTools: [] },
    };
  }

  async function readDelta(meta: NativeSourceMeta, fallbackAt: string): Promise<NativeDeltaData | undefined> {
    const { lines, nextOffset } = readCompleteLinesFrom(meta.path, meta.offset, MAX_SYNC_BYTES);
    if (lines.length === 0 && nextOffset === meta.offset) return undefined;
    const slice = mapClaudeLines(lines, {
      cursor: { openTurn: meta.openTurn ?? false, openTools: new Set(meta.openTools ?? []) },
      skipUuids: new Set(meta.uuids),
      fallbackAt,
    });
    const nextMeta: NativeSourceMeta = {
      ...meta,
      offset: nextOffset,
      uuids: mergeNativeUuids(meta.uuids, slice.uuids),
      openTurn: slice.cursor.openTurn,
      openTools: [...slice.cursor.openTools],
    };
    return {
      events: slice.events,
      nextMeta,
      ...(slice.events.length > 0 ? { preview: previewFromEvents(slice.events, "") } : {}),
      ...(slice.lastAt !== undefined ? { lastEventAt: slice.lastAt } : {}),
    };
  }

  return {
    agentKind: "claude-code",
    label: "Claude",
    isValidSessionId: (sessionId) => SESSION_ID_RE.test(sessionId),
    isAllowedPath: (path) => isPathUnderRoots(path, roots()),
    scan: (workspacePath) =>
      Promise.resolve(
        scanWorkspaceSessions(roots(), workspacePath).map((found) => ({
          sessionId: found.sessionId,
          title: found.title,
          preview: found.preview,
          updatedAt: found.updatedAt,
        })),
      ),
    locate: (workspacePath, sessionId) => findWorkspaceSessionFile(roots(), workspacePath, sessionId),
    advanceOwnTurnOffset(meta) {
      try {
        const size = statSync(meta.path).size;
        if (size <= meta.offset) return undefined;
        return { ...meta, offset: size, openTurn: false, openTools: [] };
      } catch {
        return undefined;
      }
    },
    readInitial,
    readDelta,
  };
}
