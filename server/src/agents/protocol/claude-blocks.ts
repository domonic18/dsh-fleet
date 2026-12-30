import type { ItemPatch, TranscriptEvent } from "../types.js";
import { blockKey, summarizeToolResult } from "./claude-content.js";
import { extractDiff } from "../diff.js";
import { summarize, truncate } from "../text.js";
import { toolTitle } from "../tool-title.js";
import { MAX_TEXT } from "./shared.js";

type BlockKind = "assistant" | "reasoning" | "tool";

interface BlockEntry {
  itemId: string;
  kind: BlockKind;
  text: string;
  toolName?: string;
  finalized?: boolean;
  streamed?: boolean;
}

export interface ClaudeBlocksHooks {
  emit(event: TranscriptEvent): void;
  delta(itemId: string, field: "text" | "input", delta: string): void;
  startItem(itemId: string, kind: string, extra?: ItemPatch): void;
}

// Claude 的 assistant 消息按块分批给出(thinking 一条、text 一条)，内容数组下标是块局部序号，
// 与流式 content_block 下标对不上：先按 kind 找未收尾的流式条目，再退回下标。
export function createClaudeBlocks(hooks: ClaudeBlocksHooks) {
  const { emit, delta, startItem } = hooks;
  let messageCounter = 0;
  let currentMessageId: unknown;
  let blocks = new Map<string, BlockEntry>();
  let openItems = new Map<string, BlockEntry>();

  function finalizeTextItem(itemId: string, entry: BlockEntry | undefined, kind: BlockKind, text: unknown): void {
    const value = truncate(typeof text === "string" ? text : (entry?.text ?? ""), MAX_TEXT);
    startItem(itemId, kind);
    if (entry !== undefined) entry.finalized = true;
    emit({ type: "item-final", itemId, patch: { text: value } });
    openItems.delete(itemId);
  }

  function resolveTextEntry(index: number, kind: BlockKind): BlockEntry | undefined {
    const byIndex = blocks.get(blockKey(index));
    if (byIndex?.kind === kind) return byIndex;
    for (const entry of blocks.values()) {
      if (entry.kind === kind && entry.finalized !== true) return entry;
    }
    return undefined;
  }

  function claimBlockIndex(index: number): number {
    if (!blocks.has(blockKey(index))) return index;
    let candidate = 0;
    while (blocks.has(blockKey(candidate))) candidate += 1;
    return candidate;
  }

  // 全量 assistant 消息的 content 数组只含当前块，下标与流式 content_block 对不上：
  // tool_use 按调用 id（itemId）找流式开过的条目，避免 diff/input 在 startItem 去重时丢掉
  function findToolEntry(index: number, blockId: string | undefined): BlockEntry | undefined {
    const byIndex = blocks.get(blockKey(index));
    if (blockId === undefined) return byIndex?.kind === "tool" ? byIndex : undefined;
    if (byIndex?.kind === "tool" && byIndex.itemId === blockId) return byIndex;
    for (const entry of blocks.values()) {
      if (entry.kind === "tool" && entry.itemId === blockId) return entry;
    }
    return undefined;
  }

  function finishTextBlock(index: number, kind: BlockKind, text: string): void {
    const existing = resolveTextEntry(index, kind);
    if (existing !== undefined) {
      finalizeTextItem(existing.itemId, existing, kind, text);
      return;
    }
    if (text.length === 0) return;
    const slot = claimBlockIndex(index);
    const itemId = `m${String(messageCounter)}b${String(slot)}`;
    const entry: BlockEntry = { itemId, kind, text: "" };
    blocks.set(blockKey(slot), entry);
    finalizeTextItem(itemId, entry, kind, text);
  }

  function handleStreamEvent(raw: unknown): void {
    if (raw === null || typeof raw !== "object") return;
    const event = raw as Record<string, unknown>;
    if (event.type === "message_start") {
      messageCounter += 1;
      const message = event.message as Record<string, unknown> | undefined;
      currentMessageId = message?.id;
      blocks = new Map();
      return;
    }
    if (event.type === "content_block_start") {
      const index = event.index;
      const block = event.content_block;
      if (typeof index !== "number" || block === null || typeof block !== "object") return;
      const typed = block as Record<string, unknown>;
      if (typed.type === "text" || typed.type === "thinking") {
        const kind: BlockKind = typed.type === "text" ? "assistant" : "reasoning";
        const itemId = `m${String(messageCounter)}b${String(index)}`;
        const entry: BlockEntry = { itemId, kind, text: "", streamed: true };
        blocks.set(blockKey(index), entry);
        openItems.set(itemId, entry);
        startItem(itemId, kind);
      } else if (typed.type === "tool_use") {
        const itemId = typeof typed.id === "string" && typed.id.length > 0 ? typed.id : `m${String(messageCounter)}t${String(index)}`;
        const name = typeof typed.name === "string" && typed.name.length > 0 ? typed.name : "tool";
        const entry: BlockEntry = { itemId, kind: "tool", toolName: name, text: "" };
        blocks.set(blockKey(index), entry);
        openItems.set(itemId, entry);
        startItem(itemId, "tool", { toolName: name, title: name, status: "running" });
      }
      return;
    }
    if (event.type === "content_block_delta") {
      const entry = blocks.get(blockKey(Number(event.index)));
      const payload = event.delta;
      if (entry === undefined || payload === null || typeof payload !== "object") return;
      const typed = payload as Record<string, unknown>;
      if (typed.type === "text_delta" && entry.kind === "assistant" && typeof typed.text === "string") {
        entry.text += typed.text;
        delta(entry.itemId, "text", typed.text);
      } else if (typed.type === "thinking_delta" && entry.kind === "reasoning" && typeof typed.thinking === "string") {
        entry.text += typed.thinking;
        delta(entry.itemId, "text", typed.thinking);
      } else if (typed.type === "input_json_delta" && entry.kind === "tool" && typeof typed.partial_json === "string") {
        delta(entry.itemId, "input", typed.partial_json);
      }
    }
  }

  function handleAssistantContent(message: Record<string, unknown>): void {
    if (typeof message.id === "string" && message.id !== currentMessageId) {
      messageCounter += 1;
      currentMessageId = message.id;
      blocks = new Map();
    }
    if (messageCounter === 0) messageCounter = 1;
    const content = Array.isArray(message.content) ? (message.content as unknown[]) : [];
    content.forEach((raw: unknown, index: number) => {
      if (raw === null || typeof raw !== "object") return;
      const block = raw as Record<string, unknown>;
      if (block.type === "text") {
        finishTextBlock(index, "assistant", typeof block.text === "string" ? block.text : "");
        return;
      }
      if (block.type === "thinking") {
        finishTextBlock(index, "reasoning", typeof block.thinking === "string" ? block.thinking : "");
        return;
      }
      if (block.type === "tool_use") {
        const blockId = typeof block.id === "string" && block.id.length > 0 ? block.id : undefined;
        const existing = findToolEntry(index, blockId);
        const itemId = blockId ?? existing?.itemId ?? `m${String(messageCounter)}t${String(claimBlockIndex(index))}`;
        const toolName = typeof block.name === "string" && block.name.length > 0 ? block.name : "tool";
        const diff = extractDiff(toolName, block.input);
        const input = summarize(block.input);
        // 流式开始时入参还没到，标题先只能是工具名；全量消息带来入参后补成有辨识度的摘要（命令 / 路径 / 搜索词）
        const title = toolTitle(toolName, block.input);
        if (existing !== undefined) {
          existing.toolName = toolName;
          emit({ type: "item-update", itemId, patch: { input, title, ...(diff !== undefined ? { diff } : {}) } });
        } else {
          const entry: BlockEntry = { itemId, kind: "tool", toolName, text: "" };
          if (!blocks.has(blockKey(index))) blocks.set(blockKey(index), entry);
          openItems.set(itemId, entry);
          startItem(itemId, "tool", {
            toolName,
            title,
            status: "running",
            ...(input.length > 0 ? { input } : {}),
            ...(diff !== undefined ? { diff } : {}),
          });
        }
      }
    });
  }

  function handleUserToolResults(message: unknown): void {
    const content = (message as Record<string, unknown> | null)?.content;
    if (!Array.isArray(content)) return;
    for (const raw of content) {
      if (raw === null || typeof raw !== "object") continue;
      const block = raw as Record<string, unknown>;
      if (block.type !== "tool_result") continue;
      const itemId = typeof block.tool_use_id === "string" ? block.tool_use_id : "";
      if (itemId.length === 0) continue;
      const output = summarizeToolResult(block.content);
      const status = block.is_error === true ? "failed" : "done";
      startItem(itemId, "tool", { toolName: "tool", title: "tool", status: "running" });
      openItems.delete(itemId);
      emit({ type: "item-final", itemId, patch: { status, output } });
    }
  }

  function finalizeOpenItems(): void {
    for (const [itemId, entry] of openItems) {
      if (entry.kind === "assistant" || entry.kind === "reasoning") {
        emit({ type: "item-final", itemId, patch: { text: truncate(entry.text, MAX_TEXT) } });
      } else if (entry.kind === "tool") {
        emit({ type: "item-final", itemId, patch: { status: "interrupted" } });
      }
    }
    openItems.clear();
  }

  function reset(): void {
    messageCounter = 0;
    currentMessageId = undefined;
    blocks = new Map();
    openItems = new Map();
  }

  return { handleStreamEvent, handleAssistantContent, handleUserToolResults, finalizeOpenItems, reset };
}
