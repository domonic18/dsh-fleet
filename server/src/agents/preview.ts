import { createTimeline } from "./conversation.js";
import type { TranscriptRecord } from "./types.js";

export const MAX_PREVIEW = 120;

// 列表预览：折叠换行/空白后截断，空串返回 ""（调用方据此决定是否写回记录）
export function normalizePreview(text: string, maxLength = MAX_PREVIEW): string {
  const collapsed = text.replace(/\s+/g, " ").trim();
  if (collapsed.length === 0) return "";
  return collapsed.length <= maxLength ? collapsed : `${collapsed.slice(0, maxLength - 1)}…`;
}

// 从已落库事件取对话列表预览：倒序找最近一条有正文的助手/错误/提示，找不到回落最近一条用户消息
export function latestPreview(records: readonly TranscriptRecord[]): string | undefined {
  const timeline = createTimeline();
  for (const record of records) timeline.apply(record.event);
  for (let index = timeline.entries.length - 1; index >= 0; index--) {
    const entry = timeline.entries[index];
    if (entry === undefined) continue;
    if (entry.type === "user") {
      const text = normalizePreview(entry.text);
      if (text.length > 0) return text;
      continue;
    }
    const item = entry.item;
    if (item.kind !== "assistant" && item.kind !== "error" && item.kind !== "notice") continue;
    const text = normalizePreview(typeof item.text === "string" ? item.text : "");
    if (text.length > 0) return text;
  }
  return undefined;
}
