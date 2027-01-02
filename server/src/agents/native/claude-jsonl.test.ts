import { describe, expect, it } from "vitest";
import type { TranscriptEvent } from "../types.js";
import { closeHistoryCursor, createTitleTracker, mapClaudeLines, previewFromEvents, trimMappedEvents } from "./claude-jsonl.js";
import type { HistoryCursor } from "./claude-jsonl.js";
import { createTimeline } from "../timeline.js";

const AT = "2026-12-30T08:00:00.000Z";
const line = (obj: unknown): string => JSON.stringify(obj);
const user = (uuid: string, content: unknown, extra: Record<string, unknown> = {}): string =>
  line({ type: "user", uuid, timestamp: AT, message: { role: "user", content }, ...extra });
const assistant = (uuid: string, blocks: unknown[], ts = AT): string =>
  line({ type: "assistant", uuid, timestamp: ts, message: { role: "assistant", content: blocks } });

function run(lines: string[], closeTail = true) {
  return closeTail ? mapClosed(lines) : mapClaudeLines(lines, { fallbackAt: AT });
}

function mapClosed(lines: string[], options: { cursor?: HistoryCursor; skipUuids?: ReadonlySet<string> } = {}) {
  const slice = mapClaudeLines(lines, { ...options, fallbackAt: AT });
  return { ...slice, events: [...slice.events, ...closeHistoryCursor(slice.cursor, slice.lastAt ?? AT)] };
}

describe("claude-jsonl 标题优先级", () => {
  it("custom-title > ai-title > 首条非 meta 非命令包装的 user 文本", () => {
    const tracker = createTitleTracker();
    tracker.push({ type: "ai-title", aiTitle: "AI 起的名字" });
    tracker.push(JSON.parse(user("u0", "<command-name>/clear</command-name>")) as Record<string, unknown>);
    tracker.push(JSON.parse(user("u1", "帮我修一下登录页", { isMeta: false })) as Record<string, unknown>);
    expect(tracker.title()).toBe("AI 起的名字");
    tracker.push({ customTitle: "手动命名" });
    expect(tracker.title()).toBe("手动命名");
  });

  it("isSidechain 与 isMeta 的用户输入不作为标题也不进历史", () => {
    const tracker = createTitleTracker();
    tracker.push(JSON.parse(user("u0", "子代理任务", { isSidechain: true })) as Record<string, unknown>);
    tracker.push(JSON.parse(user("u1", "元提示", { isMeta: true })) as Record<string, unknown>);
    tracker.push(JSON.parse(user("u2", "真实提问")) as Record<string, unknown>);
    expect(tracker.title()).toBe("真实提问");
    const slice = run([user("u0", "子代理任务", { isSidechain: true }), user("u1", "元提示", { isMeta: true }), user("u2", "真实提问")]);
    expect(slice.events.filter((e) => e.event.type === "user-message")).toHaveLength(1);
  });
});

describe("mapClaudeLines 物化映射", () => {
  it("工具结果行只闭合工具卡、不拆新用户回合；跨块持久 cursor 保持工具归属", () => {
    const first = run([
      user("u1", "改一下文件"),
      assistant("a1", [
        { type: "thinking", thinking: "先读文件" },
        { type: "text", text: "好的" },
        { type: "tool_use", id: "tool-1", name: "Edit", input: { file_path: "/tmp/a.ts", old_string: "x", new_string: "y" } },
      ]),
    ], false);
    expect(first.cursor.openTurn).toBe(true);
    expect(first.cursor.openTools.has("tool-1")).toBe(true);
    expect(first.events.some((e) => e.event.type === "turn-end")).toBe(false);

    const second = mapClosed(
      [
        user("u2", [{ type: "tool_result", tool_use_id: "tool-1", content: "ok done", is_error: false }]),
        user("u3", [{ type: "text", text: "再改一处" }]),
      ],
      { cursor: first.cursor },
    );
    const finalTool = second.events.find((e) => e.event.type === "item-final" && e.event.itemId === "tool-1")?.event;
    expect(finalTool).toMatchObject({ patch: { status: "done", output: "ok done" } });
    const userMsgs = [...first.events, ...second.events].filter((e) => e.event.type === "user-message");
    expect(userMsgs.map((m) => (m.event as { text: string }).text)).toEqual(["改一下文件", "再改一处"]);
    expect(second.cursor.openTurn).toBe(false);
  });

  it("跳过 isMeta/isSidechain/命令包装；未闭合工具收尾置 interrupted 且时间戳用历史时间", () => {
    const t1 = "2026-11-01T01:02:03.000Z";
    const slice = mapClosed(
      [
        line({ type: "user", uuid: "m1", isMeta: true, timestamp: t1, message: { content: "内部注入" } }),
        user("u1", "开始", { timestamp: t1 }),
        assistant("a1", [{ type: "tool_use", id: "t1", name: "Bash", input: { command: "sleep 5" } }], t1),
      ],
      {},
    );
    expect(slice.events[0]?.event).toEqual({ type: "user-message", text: "开始" });
    expect(slice.events.every((e) => e.at === t1)).toBe(true);
    const unfinished = slice.events.find((e) => e.event.type === "item-final")?.event as { patch: { status: string } };
    expect(unfinished.patch.status).toBe("interrupted");

    const timeline = createTimeline();
    for (const item of slice.events) timeline.apply(item.event);
    timeline.finalize(false);
    for (const item of timeline.items.values()) expect(item.finished).toBe(true);
    expect(timeline.items.get("t1")?.status).toBe("interrupted");
  });

  it("skipUuids 跳过已导入记录，preview 取最后一条正文", () => {
    const l1 = user("skip-me", "旧问题");
    const l2 = assistant("a-new", [{ type: "text", text: "新回答" }]);
    const slice = mapClosed([l1, l2], { skipUuids: new Set(["skip-me"]) });
    expect(slice.uuids).toEqual(["a-new"]);
    expect(previewFromEvents(slice.events, "")).toBe("新回答");
  });

  it("trimMappedEvents 优先从 user-message 轮边界截断", () => {
    const many = run([user("u1", "一"), assistant("a1", [{ type: "text", text: "甲" }]), user("u2", "二"), assistant("a2", [{ type: "text", text: "乙" }])]).events;
    const trimmed = trimMappedEvents(many, 6);
    expect(trimmed.dropped).toBe(true);
    expect(trimmed.kept[0]?.event.type).toBe("user-message");
    expect((trimmed.kept[0] as { event: TranscriptEvent }).event).toEqual({ type: "user-message", text: "二" });
  });
});
