import type { TranscriptEvent } from "../types.js";
import { summarize } from "../text.js";
import { extractDiff } from "../diff.js";
import { toolTitle } from "../tool-title.js";
import { summarizeToolResult } from "../protocol/claude-content.js";
import { normalizePreview } from "../preview.js";
import { isRecord, parseJsonObjectText } from "../../shared/json.js";

export const SESSION_ID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const COMMAND_WRAPPER_RE = /^<(local-command-caveat|command-name|command-message|local-command-stdout|bash-stdout|bash-stderr)\b/;

export interface NativeSessionSummary {
  sessionId: string;
  title: string;
  preview: string;
  updatedAt: string;
}

export interface HistoryCursor {
  openTurn: boolean;
  openTools: Set<string>;
}

export interface MappedEvent {
  at: string;
  event: TranscriptEvent;
}

export interface MappedSlice {
  events: MappedEvent[];
  uuids: string[];
  cursor: HistoryCursor;
  firstAt?: string;
  lastAt?: string;
  lastPreview?: string;
}

export function parseJsonLine(line: string): Record<string, unknown> | undefined {
  return parseJsonObjectText(line);
}

export function normalizeIso(timestamp: unknown): string | undefined {
  if (typeof timestamp !== "string") return undefined;
  const ms = Date.parse(timestamp);
  return Number.isNaN(ms) ? undefined : new Date(ms).toISOString();
}

function isSkippedLine(obj: Record<string, unknown>): boolean {
  return obj.isSidechain === true || obj.isMeta === true;
}

function blocksOf(obj: Record<string, unknown>): Record<string, unknown>[] {
  const content = isRecord(obj.message) ? obj.message.content : undefined;
  return Array.isArray(content) ? content.filter(isRecord) : [];
}

export function userPromptText(obj: Record<string, unknown>): string | undefined {
  if (obj.type !== "user" || isSkippedLine(obj) || !isRecord(obj.message)) return undefined;
  const content = obj.message.content;
  if (typeof content === "string") {
    const text = content.trim();
    return text.length > 0 && !COMMAND_WRAPPER_RE.test(text) ? text : undefined;
  }
  if (!Array.isArray(content)) return undefined;
  const parts: string[] = [];
  for (const block of content.filter(isRecord)) {
    if (block.type === "text" && typeof block.text === "string") parts.push(block.text);
  }
  const text = parts.join("\n").trim();
  return text.length > 0 && !COMMAND_WRAPPER_RE.test(text) ? text : undefined;
}

export interface TitleTracker {
  push(obj: Record<string, unknown>): void;
  title(): string | undefined;
}

// 标题优先级 custom-title > ai-title > 首条真人 user 文本（与原生列表展示口径一致）
export function createTitleTracker(): TitleTracker {
  let custom: string | undefined;
  let ai: string | undefined;
  let firstUser: string | undefined;
  return {
    push(obj) {
      if (typeof obj.customTitle === "string" && obj.customTitle.trim().length > 0) custom = obj.customTitle.trim();
      if (obj.type === "ai-title" && typeof obj.aiTitle === "string" && obj.aiTitle.trim().length > 0) ai = obj.aiTitle.trim();
      if (firstUser === undefined) {
        const prompt = userPromptText(obj);
        if (prompt !== undefined) firstUser = prompt;
      }
    },
    title() {
      const value = custom ?? ai ?? firstUser;
      return value === undefined ? undefined : normalizePreview(value, 80);
    },
  };
}

export function previewFromEvents(events: readonly MappedEvent[], fallback: string): string {
  let latest = normalizePreview(fallback);
  for (const { event } of events) {
    if (event.type === "user-message") latest = normalizePreview(event.text);
    else if (event.type === "item-final" && typeof event.patch.text === "string" && event.patch.text.trim().length > 0) {
      latest = normalizePreview(event.patch.text);
    }
  }
  return latest;
}

function extractToolResults(obj: Record<string, unknown>): { id: string; content: unknown; isError: boolean }[] {
  if (obj.type !== "user" || isSkippedLine(obj) || !isRecord(obj.message) || !Array.isArray(obj.message.content)) return [];
  const results: { id: string; content: unknown; isError: boolean }[] = [];
  for (const block of obj.message.content.filter(isRecord)) {
    if (block.type === "tool_result" && typeof block.tool_use_id === "string") {
      results.push({ id: block.tool_use_id, content: block.content, isError: block.is_error === true });
    }
  }
  return results;
}

export function closeHistoryCursor(cursor: HistoryCursor, at: string): MappedEvent[] {
  const out: MappedEvent[] = [];
  for (const id of cursor.openTools) {
    out.push({ at, event: { type: "item-final", itemId: id, patch: { status: "interrupted" } } });
  }
  cursor.openTools.clear();
  if (cursor.openTurn) {
    out.push({ at, event: { type: "turn-end", status: "ok" } });
    cursor.openTurn = false;
  }
  return out;
}

// 只映射给定完整行，不收敛回合尾态（跨块续传依赖 cursor 保留未闭合回合）；导入收尾由 closeHistoryCursor 单独调用
export function mapClaudeLines(
  lines: readonly string[],
  options: { cursor?: HistoryCursor; skipUuids?: ReadonlySet<string>; fallbackAt: string; tracker?: TitleTracker },
): MappedSlice {
  const cursor: HistoryCursor = {
    openTurn: options.cursor?.openTurn ?? false,
    openTools: new Set(options.cursor?.openTools ?? []),
  };
  const events: MappedEvent[] = [];
  const uuids: string[] = [];
  let lastAt = options.fallbackAt;
  let lastPreview: string | undefined;
  let fallbackCounter = 0;

  const push = (at: string, event: TranscriptEvent): void => {
    events.push({ at, event });
  };
  const closeTurn = (at: string): void => {
    for (const item of closeHistoryCursor(cursor, at)) events.push(item);
  };

  for (const line of lines) {
    if (line.trim().length === 0) continue;
    const obj = parseJsonLine(line);
    if (obj === undefined) continue;
    options.tracker?.push(obj);
    const uuid = typeof obj.uuid === "string" ? obj.uuid : undefined;
    if (uuid !== undefined) {
      if (options.skipUuids?.has(uuid)) continue;
      uuids.push(uuid);
    }
    const at = normalizeIso(obj.timestamp) ?? lastAt;
    lastAt = at;

    if (obj.type === "user") {
      if (isSkippedLine(obj)) continue;
      const prompt = userPromptText(obj);
      if (prompt !== undefined) {
        closeTurn(at);
        push(at, { type: "user-message", text: prompt });
        push(at, { type: "turn-start" });
        cursor.openTurn = true;
        lastPreview = normalizePreview(prompt);
        continue;
      }
      for (const result of extractToolResults(obj)) {
        if (!cursor.openTools.has(result.id)) continue;
        push(at, { type: "item-final", itemId: result.id, patch: { status: result.isError ? "failed" : "done", output: summarizeToolResult(result.content) } });
        cursor.openTools.delete(result.id);
      }
      continue;
    }

    if (obj.type !== "assistant" || isSkippedLine(obj)) continue;
    if (!cursor.openTurn) {
      push(at, { type: "turn-start" });
      cursor.openTurn = true;
    }
    const blocks = blocksOf(obj);
    for (let index = 0; index < blocks.length; index++) {
      const block = blocks[index];
      if (block === undefined) continue;
      if (block.type === "text" && typeof block.text === "string" && block.text.trim().length > 0) {
        const itemId = `${uuid ?? `syn-${String(fallbackCounter++)}`}:t${String(index)}`;
        push(at, { type: "item-start", itemId, kind: "assistant", status: "running" });
        push(at, { type: "item-final", itemId, patch: { text: block.text, status: "done" } });
        lastPreview = normalizePreview(block.text);
      } else if (block.type === "thinking" && typeof block.thinking === "string" && block.thinking.trim().length > 0) {
        const itemId = `${uuid ?? `syn-${String(fallbackCounter++)}`}:r${String(index)}`;
        push(at, { type: "item-start", itemId, kind: "reasoning", status: "running" });
        push(at, { type: "item-final", itemId, patch: { text: block.thinking, status: "done" } });
      } else if (block.type === "tool_use" && typeof block.id === "string") {
        const toolName = typeof block.name === "string" && block.name.length > 0 ? block.name : "tool";
        const diff = extractDiff(toolName, block.input);
        push(at, {
          type: "item-start",
          itemId: block.id,
          kind: "tool",
          toolName,
          title: toolTitle(toolName, block.input),
          input: summarize(block.input),
          status: "running",
          ...(diff !== undefined ? { diff } : {}),
        });
        cursor.openTools.add(block.id);
      }
    }
  }

  const slice: MappedSlice = { events, uuids, cursor, lastAt };
  const first = events[0];
  if (first !== undefined) {
    slice.firstAt = first.at;
    slice.lastPreview = previewFromEvents(events, lastPreview ?? "");
  }
  return slice;
}

// 尾部保留不超过 maxEvents 的事件，优先从 user-message 轮边界切，避免首轮半个回合
export function trimMappedEvents(events: readonly MappedEvent[], maxEvents: number): { kept: MappedEvent[]; dropped: boolean } {
  if (events.length <= maxEvents) return { kept: [...events], dropped: false };
  const limit = Math.max(2, maxEvents);
  const startMin = events.length - limit;
  for (let index = startMin; index < events.length; index++) {
    if (events[index]?.event.type === "user-message" && index > 0) {
      return { kept: events.slice(index), dropped: true };
    }
  }
  return { kept: events.slice(startMin), dropped: true };
}
