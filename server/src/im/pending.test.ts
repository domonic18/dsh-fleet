import { describe, expect, it } from "vitest";
import { createTimeline } from "../agents/timeline.js";
import type { TimelineProjection } from "../agents/timeline.js";
import type { TranscriptEvent } from "../agents/types.js";
import { decisionFor, hasUnanswerableRequest, pendingFromItem, pendingRequests, viewOf } from "./pending.js";

const APPROVAL: TranscriptEvent = {
  type: "item-start",
  itemId: "a1",
  kind: "approval",
  requestId: "r1",
  title: "命令执行审批",
  detail: "rm -rf build",
  options: [
    { id: "accept", label: "允许", kind: "allow" },
    { id: "decline", label: "拒绝", kind: "deny" },
  ],
  status: "pending",
};

const QUESTION: TranscriptEvent = {
  type: "item-start",
  itemId: "q1",
  kind: "question",
  requestId: "r2",
  questions: [{ id: "q-0", question: "用哪个方案？", options: [{ label: "A" }, { label: "B" }] }],
  status: "pending",
};

function timelineOf(events: TranscriptEvent[]): TimelineProjection {
  const timeline = createTimeline();
  for (const event of events) timeline.apply(event);
  return { entries: timeline.entries, turn: timeline.turn };
}

describe("待应答请求投影", () => {
  it("从时间线按出现顺序取出待应答请求", () => {
    const requests = pendingRequests(timelineOf([APPROVAL, QUESTION]));
    expect(requests.map((request) => request.requestId)).toEqual(["r1", "r2"]);
    expect(requests[0]).toMatchObject({ kind: "approval", title: "命令执行审批", detail: "rm -rf build" });
    expect(viewOf(requests[1]!)).toEqual({ kind: "question", title: "用哪个方案？", options: [{ id: "A", label: "A" }, { id: "B", label: "B" }] });
  });

  it("已处理的请求不再是待应答", () => {
    const resolved: TranscriptEvent = { type: "item-final", itemId: "a1", patch: { status: "resolved", decision: { optionId: "accept" } } };
    expect(pendingRequests(timelineOf([APPROVAL, resolved]))).toEqual([]);
  });

  it("多问题提问与无选项审批在 IM 端答不了", () => {
    const multi: TranscriptEvent = { type: "item-start", itemId: "q2", kind: "question", requestId: "r3", questions: [{ id: "a", question: "一" }, { id: "b", question: "二" }], status: "pending" };
    const bare: TranscriptEvent = { type: "item-start", itemId: "a2", kind: "approval", requestId: "r4", title: "审批", status: "pending" };
    expect(pendingFromItem(multi)).toBeUndefined();
    expect(pendingFromItem(bare)).toBeUndefined();
    expect(hasUnanswerableRequest(timelineOf([multi]))).toBe(true);
    expect(hasUnanswerableRequest(timelineOf([bare, APPROVAL]))).toBe(true);
    expect(hasUnanswerableRequest(timelineOf([APPROVAL, QUESTION]))).toBe(false);
  });

  it("字段形状不对的条目不产生请求", () => {
    expect(pendingFromItem({ itemId: "a", kind: "approval", status: "pending" })).toBeUndefined();
    expect(pendingFromItem({ itemId: "a", kind: "approval", status: "pending", requestId: "r", options: [{ id: 1, label: "x" }] })).toBeUndefined();
    expect(pendingFromItem({ itemId: "a", kind: "tool", status: "pending", requestId: "r" })).toBeUndefined();
  });
});

describe("文字应答", () => {
  const approval = pendingFromItem(APPROVAL)!;
  const question = pendingFromItem(QUESTION)!;

  it("审批只认编号", () => {
    expect(decisionFor(approval, "1")).toEqual({ decision: { optionId: "accept" }, label: "允许" });
    expect(decisionFor(approval, " 2 ")).toEqual({ decision: { optionId: "decline" }, label: "拒绝" });
    for (const text of ["0", "3", "允许", "yes", "1. allow", ""]) expect(decisionFor(approval, text)).toBeUndefined();
  });

  it("提问认编号，也接受直接输入的答案", () => {
    expect(decisionFor(question, "2")).toEqual({ decision: { answers: { "q-0": { answers: ["B"] } } }, label: "B" });
    expect(decisionFor(question, "用 C 方案")).toEqual({ decision: { answers: { "q-0": { answers: ["用 C 方案"] } } }, label: "用 C 方案" });
    // 编号超出选项范围 = 当作字面答案，不误选
    expect(decisionFor(question, "9")?.label).toBe("9");
    expect(decisionFor(question, "   ")).toBeUndefined();
  });
});
