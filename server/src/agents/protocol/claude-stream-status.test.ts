import { describe, expect, it } from "vitest";
import type { TranscriptEvent } from "../types.js";
import { createClaudeStreamProtocol } from "./claude-stream.js";
import { createTimeline } from "../timeline.js";

function setup() {
  const events: TranscriptEvent[] = [];
  const protocol = createClaudeStreamProtocol({
    write: () => {},
    emit: (event) => events.push(event),
    delta: () => {},
    meta: () => {},
  });
  protocol.start({ cwd: "/tmp" });
  return { protocol, events };
}

describe("claude-stream 长静默阶段状态提示", () => {
  it("compacting 与 compact_boundary 原位更新同一张 notice 卡，其余高频 system 帧不刷屏", () => {
    const { protocol, events } = setup();
    protocol.prompt({ text: "我们之前聊了什么？" });
    protocol.handleLine(JSON.stringify({ type: "system", subtype: "status", status: "compacting", session_id: "s1" }));
    protocol.handleLine(JSON.stringify({ type: "system", subtype: "status", status: "compacting", session_id: "s1" }));
    protocol.handleLine(JSON.stringify({ type: "system", subtype: "status", status: "requesting", session_id: "s1" }));
    protocol.handleLine(JSON.stringify({ type: "system", subtype: "thinking_tokens", estimated_tokens: 5, session_id: "s1" }));
    protocol.handleLine(JSON.stringify({ type: "system", subtype: "compact_boundary", session_id: "s1" }));

    const notices = events.filter((e) => (e.type === "item-start" && e.kind === "notice") || e.type === "item-update");
    expect(notices).toHaveLength(2);
    expect(notices[0]).toMatchObject({ type: "item-start", kind: "notice", text: expect.stringContaining("自动压缩") });

    const timeline = createTimeline();
    timeline.apply({ type: "turn-start" });
    for (const event of events) timeline.apply(event);
    const items = [...timeline.items.values()];
    expect(items).toHaveLength(1);
    expect(items[0]?.kind).toBe("notice");
    expect(items[0]?.text).toContain("已压缩完成");
    expect(items[0]?.finished).toBe(true);
  });

  it("api_retry 展示重试次数/间隔与错误码且不泄露大段错误体，跨回合 itemId 不串用", () => {
    const { protocol, events } = setup();
    protocol.prompt({ text: "第一问" });
    protocol.handleLine(
      JSON.stringify({ type: "system", subtype: "api_retry", attempt: 2, max_retries: 10, retry_delay_ms: 3000, error_status: 429, session_id: "s1" }),
    );
    protocol.handleLine(JSON.stringify({ type: "result", subtype: "success", is_error: false, session_id: "s1" }));
    protocol.prompt({ text: "第二问" });
    protocol.handleLine(JSON.stringify({ type: "system", subtype: "api_retry", attempt: 1, max_retries: 8, retry_delay_ms: 1000, session_id: "s1" }));

    const starts = events.filter((e) => e.type === "item-start" && e.kind === "notice");
    expect(starts).toHaveLength(2);
    expect(starts[0]).toMatchObject({ text: expect.stringContaining("HTTP 429") });
    expect((starts[0] as { text: string }).text).toContain("3 秒后");
    expect(starts[0]).not.toEqual(starts[1]);
    expect((starts[0] as { itemId: string }).itemId).not.toBe((starts[1] as { itemId: string }).itemId);
    expect((starts[1] as { text: string }).text).toContain("1/8");
  });
});
