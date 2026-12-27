import type { DeltaField, ItemPatch, TranscriptEvent } from "../types.js";
import { truncate } from "../text.js";
import { extractText, MAX_TEXT, toolCallPatch, toolCallStart } from "./acp-content.js";

interface ActiveText {
  itemId: string;
  text: string;
}

interface OpenEntry {
  kind: "assistant" | "reasoning" | "tool";
}

// ACP 条目生命周期：session/update 的消息/思考块交替自动收尾、tool_call 状态推进。
export function createAcpItems(hooks: { emit(event: TranscriptEvent): void; delta(itemId: string, field: DeltaField, delta: string): void }) {
  const { emit, delta } = hooks;
  let activeAssistant: ActiveText | undefined;
  let activeThought: ActiveText | undefined;
  let chunkCounter = 0;
  const openItems = new Map<string, OpenEntry>();
  const startedItems = new Set<string>();

  function startItem(itemId: string, kind: string, extra: Record<string, unknown> = {}): void {
    if (startedItems.has(itemId)) return;
    startedItems.add(itemId);
    emit({ type: "item-start", itemId, kind, ...(extra as ItemPatch) });
  }

  function markStarted(itemId: string): void {
    startedItems.add(itemId);
  }

  function finalizeActiveText(): void {
    if (activeAssistant !== undefined) {
      const { itemId, text } = activeAssistant;
      activeAssistant = undefined;
      openItems.delete(itemId);
      emit({ type: "item-final", itemId, patch: { text: truncate(text, MAX_TEXT) } });
    }
    if (activeThought !== undefined) {
      const { itemId, text } = activeThought;
      activeThought = undefined;
      openItems.delete(itemId);
      emit({ type: "item-final", itemId, patch: { text: truncate(text, MAX_TEXT) } });
    }
  }

  function interruptOpenTools(): void {
    for (const [itemId, entry] of openItems) {
      if (entry.kind === "tool") emit({ type: "item-final", itemId, patch: { status: "interrupted" } });
    }
    openItems.clear();
  }

  function handleSessionUpdate(params: unknown): void {
    const record = params as Record<string, unknown> | undefined;
    const update = (record?.update ?? record) as Record<string, unknown> | undefined;
    const kind = update?.sessionUpdate;
    if (kind === "agent_message_chunk") {
      const text = extractText(update?.content);
      if (text.length === 0) return;
      if (activeAssistant === undefined) {
        if (activeThought !== undefined) {
          const { itemId, text: thought } = activeThought;
          activeThought = undefined;
          openItems.delete(itemId);
          emit({ type: "item-final", itemId, patch: { text: truncate(thought, MAX_TEXT) } });
        }
        chunkCounter += 1;
        const itemId = `acp-m${String(chunkCounter)}`;
        activeAssistant = { itemId, text: "" };
        openItems.set(itemId, { kind: "assistant" });
        startItem(itemId, "assistant");
      }
      activeAssistant.text += text;
      delta(activeAssistant.itemId, "text", text);
      return;
    }
    if (kind === "agent_thought_chunk") {
      const text = extractText(update?.content);
      if (text.length === 0) return;
      if (activeThought === undefined) {
        if (activeAssistant !== undefined) {
          const { itemId, text: assistantText } = activeAssistant;
          activeAssistant = undefined;
          openItems.delete(itemId);
          emit({ type: "item-final", itemId, patch: { text: truncate(assistantText, MAX_TEXT) } });
        }
        chunkCounter += 1;
        const itemId = `acp-t${String(chunkCounter)}`;
        activeThought = { itemId, text: "" };
        openItems.set(itemId, { kind: "reasoning" });
        startItem(itemId, "reasoning");
      }
      activeThought.text += text;
      delta(activeThought.itemId, "text", text);
      return;
    }
    if (kind === "tool_call") {
      if (update === undefined) return;
      finalizeActiveText();
      const start = toolCallStart(update);
      if (start === undefined) return;
      openItems.set(start.toolCallId, { kind: "tool" });
      startItem(start.toolCallId, "tool", start.meta);
      return;
    }
    if (kind === "tool_call_update") {
      if (update === undefined) return;
      const result = toolCallPatch(update);
      if (result === undefined) return;
      const { toolCallId, status, patch } = result;
      if (status === "done" || status === "failed") {
        startItem(toolCallId, "tool", { toolName: "tool", title: patch.title ?? "tool", status: "running" });
        delete patch.status;
        openItems.delete(toolCallId);
        emit({ type: "item-final", itemId: toolCallId, patch: { ...(patch as ItemPatch), status } });
      } else {
        emit({ type: "item-update", itemId: toolCallId, patch: patch as ItemPatch });
      }
    }
  }

  function reset(): void {
    activeAssistant = undefined;
    activeThought = undefined;
    chunkCounter = 0;
    openItems.clear();
    startedItems.clear();
  }

  return { handleSessionUpdate, finalizeActiveText, interruptOpenTools, startItem, markStarted, reset };
}
