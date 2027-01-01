import type { TimelineProjection } from "../agents/timeline.js";
import type { PromptOptionView, PromptView } from "./types.js";

export interface PendingRequest extends PromptView {
  requestId: string;
  itemId: string;
  // 提问的题目 id（answers 的键）；审批没有
  questionId?: string;
}

interface RawItem {
  itemId?: unknown;
  kind?: unknown;
  status?: unknown;
  requestId?: unknown;
  title?: unknown;
  detail?: unknown;
  options?: unknown;
  questions?: unknown;
}

function text(value: unknown, max = 500): string {
  return typeof value === "string" ? value.slice(0, max) : "";
}

// 提问的选项只有文字：编号对应的答案就是选项文字本身
function questionOptions(raw: unknown): PromptOptionView[] {
  if (!Array.isArray(raw)) return [];
  const options: PromptOptionView[] = [];
  for (const entry of raw) {
    if (entry === null || typeof entry !== "object") continue;
    const label = text((entry as Record<string, unknown>).label, 200);
    if (label.length > 0) options.push({ id: label, label });
  }
  return options;
}

function optionViews(raw: unknown): PromptOptionView[] {
  if (!Array.isArray(raw)) return [];
  const options: PromptOptionView[] = [];
  for (const entry of raw) {
    if (entry === null || typeof entry !== "object") continue;
    const record = entry as Record<string, unknown>;
    const id = text(record.id, 200);
    const label = text(record.label, 200);
    if (id.length > 0 && label.length > 0) options.push({ id, label });
  }
  return options;
}

// 时间线条目与 item-start 事件同形（字段都在顶层），两种来源共用一个解析。
// 多问题提问、没带选项的审批在 IM 端答不了：返回 undefined，由调用方提示去 fleet 处理
export function pendingFromItem(raw: RawItem): PendingRequest | undefined {
  if (raw.status !== "pending" || typeof raw.itemId !== "string" || raw.itemId.length === 0) return undefined;
  const requestId = text(raw.requestId, 200);
  if (requestId.length === 0) return undefined;
  const detail = text(raw.detail);
  const base = { requestId, itemId: raw.itemId, ...(detail.length > 0 ? { detail } : {}) };
  if (raw.kind === "approval") {
    const options = optionViews(raw.options);
    if (options.length === 0) return undefined;
    const title = text(raw.title);
    return { ...base, kind: "approval", title: title.length > 0 ? title : "审批请求", options };
  }
  if (raw.kind !== "question" || !Array.isArray(raw.questions) || raw.questions.length !== 1) return undefined;
  const question = raw.questions[0];
  if (question === null || typeof question !== "object") return undefined;
  const record = question as Record<string, unknown>;
  const questionId = text(record.id, 200);
  if (questionId.length === 0) return undefined;
  const title = text(record.question);
  const options = questionOptions(record.options);
  return { ...base, kind: "question", title: title.length > 0 ? title : "提问", questionId, options };
}

export function pendingRequests(timeline: TimelineProjection): PendingRequest[] {
  const requests: PendingRequest[] = [];
  for (const entry of timeline.entries) {
    if (entry.type !== "item") continue;
    const request = pendingFromItem(entry.item);
    if (request !== undefined) requests.push(request);
  }
  return requests;
}

// 有待应答请求、但 IM 端答不了（多问题提问等）
export function hasUnanswerableRequest(timeline: TimelineProjection): boolean {
  return timeline.entries.some((entry) => {
    if (entry.type !== "item" || entry.item.status !== "pending" || (entry.item.kind !== "approval" && entry.item.kind !== "question")) return false;
    return pendingFromItem(entry.item) === undefined;
  });
}

export function viewOf(request: PendingRequest): PromptView {
  return { kind: request.kind, title: request.title, options: request.options, ...(request.detail === undefined ? {} : { detail: request.detail }) };
}

function pick(options: readonly PromptOptionView[], text: string): PromptOptionView | undefined {
  if (!/^\d{1,2}$/.test(text)) return undefined;
  return options[Number(text) - 1];
}

// 审批只认编号；提问认编号（选项文字），也接受直接输入的答案
export function decisionFor(request: PendingRequest, text: string): { decision: Record<string, unknown>; label: string } | undefined {
  const trimmed = text.trim();
  const option = pick(request.options, trimmed);
  if (request.kind === "approval") {
    return option === undefined ? undefined : { decision: { optionId: option.id }, label: option.label };
  }
  if (request.questionId === undefined) return undefined;
  const answer = option?.label ?? trimmed;
  if (answer.length === 0) return undefined;
  return { decision: { answers: { [request.questionId]: { answers: [answer] } } }, label: answer };
}
