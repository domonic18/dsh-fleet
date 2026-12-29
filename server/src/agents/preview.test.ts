import { describe, expect, it } from "vitest";
import { latestPreview, normalizePreview } from "./preview.js";
import type { TranscriptEvent, TranscriptRecord } from "./types.js";

function records(events: TranscriptEvent[]): TranscriptRecord[] {
  return events.map((event, index) => ({ conversationId: "c1", seq: index, at: "2026-12-29T00:00:00.000Z", event }));
}

describe("normalizePreview", () => {
  it("collapses whitespace and truncates long text with an ellipsis", () => {
    expect(normalizePreview("  第一行\n\n  第二行\t第三列 ")).toBe("第一行 第二行 第三列");
    expect(normalizePreview("   ")).toBe("");
    const long = normalizePreview("字".repeat(200));
    expect(long).toHaveLength(120);
    expect(long.endsWith("…")).toBe(true);
  });
});

describe("latestPreview", () => {
  it("prefers the last assistant text over the user message", () => {
    const preview = latestPreview(
      records([
        { type: "user-message", text: "帮我修个 bug" },
        { type: "turn-start" },
        { type: "item-start", itemId: "a1", kind: "assistant" },
        { type: "item-final", itemId: "a1", patch: { text: "已经修好了" } },
        { type: "turn-end", status: "ok" },
      ]),
    );
    expect(preview).toBe("已经修好了");
  });

  it("falls back to the user message when the assistant produced no text", () => {
    const preview = latestPreview(
      records([
        { type: "user-message", text: "列个目录" },
        { type: "turn-start" },
        { type: "item-start", itemId: "t1", kind: "tool", toolName: "Bash", status: "running" },
        { type: "turn-end", status: "ok" },
      ]),
    );
    expect(preview).toBe("列个目录");
  });

  it("uses the newest turn across multiple turns and returns undefined when empty", () => {
    const preview = latestPreview(
      records([
        { type: "user-message", text: "旧问题" },
        { type: "item-start", itemId: "a1", kind: "assistant" },
        { type: "item-final", itemId: "a1", patch: { text: "旧回答" } },
        { type: "user-message", text: "新问题" },
        { type: "item-start", itemId: "a2", kind: "error", text: "出错了" },
      ]),
    );
    expect(preview).toBe("出错了");
    expect(latestPreview([])).toBeUndefined();
    expect(latestPreview(records([{ type: "user-message", text: "  " }]))).toBeUndefined();
  });
});
