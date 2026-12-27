import type { DeltaField, ItemPatch, TranscriptEvent } from "../types.js";
import { truncate } from "../text.js";
import { reasoningText, toolPatch, toolStartMeta } from "./codex-helpers.js";

const MAX_TEXT = 20000;
const KNOWN_TOOLS = ["commandExecution", "mcpToolCall", "webSearch", "fileChange"];

interface OpenEntry {
  kind: "assistant" | "reasoning" | "tool";
  text?: string;
}

// Codex item 生命周期：item/started / item/completed / 增量与回合收尾，状态为单进程单协议实例所有。
export function createCodexItems(hooks: { emit(event: TranscriptEvent): void; delta(itemId: string, field: DeltaField, delta: string): void }) {
  const { emit, delta } = hooks;
  const openItems = new Map<string, OpenEntry>();
  const startedItems = new Set<string>();

  function startItem(itemId: string, kind: string, extra: Record<string, unknown> = {}): void {
    if (startedItems.has(itemId)) return;
    startedItems.add(itemId);
    emit({ type: "item-start", itemId, kind, ...(extra as ItemPatch) });
  }

  function finishItem(itemId: string, patch: Record<string, unknown>): void {
    startedItems.add(itemId);
    openItems.delete(itemId);
    emit({ type: "item-final", itemId, patch: patch as ItemPatch });
  }

  function markStarted(itemId: string): void {
    startedItems.add(itemId);
  }

  function toolStart(item: Record<string, unknown>, itemId: string): void {
    startItem(itemId, "tool", toolStartMeta(item));
    openItems.set(itemId, { kind: "tool" });
  }

  function handleItemStarted(params: unknown): void {
    const record = params as Record<string, unknown> | undefined;
    const item = (record?.item ?? record) as Record<string, unknown> | undefined;
    if (item === undefined) return;
    const itemId = typeof item.id === "string" && item.id.length > 0 ? item.id : undefined;
    if (itemId === undefined || startedItems.has(itemId)) return;
    if (item.type === "agentMessage") {
      startItem(itemId, "assistant");
      openItems.set(itemId, { kind: "assistant", text: "" });
    } else if (item.type === "reasoning") {
      startItem(itemId, "reasoning");
      openItems.set(itemId, { kind: "reasoning", text: "" });
    } else {
      toolStart(item, itemId);
    }
  }

  function handleItemCompleted(params: unknown): void {
    const record = params as Record<string, unknown> | undefined;
    const item = (record?.item ?? record) as Record<string, unknown> | undefined;
    if (item === undefined) return;
    const itemId = typeof item.id === "string" && item.id.length > 0 ? item.id : undefined;
    if (itemId === undefined) return;
    const entry = openItems.get(itemId);
    if (item.type === "agentMessage") {
      const text = typeof item.text === "string" ? item.text : (entry?.text ?? "");
      startItem(itemId, "assistant");
      finishItem(itemId, { text: truncate(text, MAX_TEXT) });
      return;
    }
    if (item.type === "reasoning") {
      const text = reasoningText(item) ?? entry?.text ?? "";
      startItem(itemId, "reasoning");
      finishItem(itemId, { text: truncate(text, MAX_TEXT) });
      return;
    }
    if (entry?.kind !== "tool") {
      if (!KNOWN_TOOLS.includes(String(item.type)) && !startedItems.has(itemId)) return;
      if (!startedItems.has(itemId)) toolStart(item, itemId);
    }
    finishItem(itemId, toolPatch(item));
  }

  function handleDelta(method: string, params: unknown): void {
    const record = params as Record<string, unknown> | undefined;
    const itemId = typeof record?.itemId === "string" ? record.itemId : "";
    if (itemId.length === 0) return;
    if (method === "item/agentMessage/delta" || method.startsWith("item/reasoning/")) {
      const text = record?.delta ?? record?.textDelta ?? record?.text;
      if (typeof text !== "string" || text.length === 0) return;
      const entry = openItems.get(itemId);
      if (entry !== undefined) entry.text = `${entry.text ?? ""}${text}`;
      delta(itemId, "text", text);
      return;
    }
    if (method === "item/commandExecution/outputDelta" || method === "item/fileChange/outputDelta") {
      const text = record?.delta;
      if (typeof text !== "string" || text.length === 0) return;
      delta(itemId, "output", text);
    }
  }

  function closeTurn(): void {
    for (const [itemId, entry] of openItems) {
      if (entry.kind === "assistant" || entry.kind === "reasoning") {
        emit({ type: "item-final", itemId, patch: { text: truncate(entry.text ?? "", MAX_TEXT) } });
      } else {
        emit({ type: "item-final", itemId, patch: { status: "interrupted" } });
      }
    }
    openItems.clear();
  }

  function reset(): void {
    openItems.clear();
    startedItems.clear();
  }

  return { handleItemStarted, handleItemCompleted, handleDelta, closeTurn, reset, markStarted };
}
