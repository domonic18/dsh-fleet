import { PACKAGE_VERSION } from "../../shared/version.js";
import type { ApprovalOption, Question, QuestionAnswers } from "../types.js";
import { firstLine, summarize, truncate } from "../text.js";
import { changedPathsTitle, toolTitle } from "../tool-title.js";
import { MAX_OUTPUT } from "./shared.js";

export const APPROVAL_METHODS = new Set([
  "item/commandExecution/requestApproval",
  "item/fileChange/requestApproval",
  "item/permissions/requestApproval",
]);

export const APPROVAL_OPTIONS: ApprovalOption[] = [
  { id: "accept", label: "允许", kind: "allow_once" },
  { id: "acceptForSession", label: "本会话内允许", kind: "allow_always" },
  { id: "decline", label: "拒绝", kind: "deny" },
  { id: "cancel", label: "取消", kind: "deny" },
];

export function extractThreadId(result: unknown): string | undefined {
  if (result === null || typeof result !== "object") return undefined;
  const record = result as Record<string, unknown>;
  if (typeof record.threadId === "string" && record.threadId.length > 0) return record.threadId;
  const thread = record.thread as Record<string, unknown> | undefined;
  if (typeof thread?.id === "string" && thread.id.length > 0) return thread.id;
  if (typeof record.id === "string" && record.id.length > 0) return record.id;
  return undefined;
}

// 协议握手与 model-probe 探测共用，防止两处 clientInfo 漂移
export function codexInitializeParams(): Record<string, unknown> {
  return {
    clientInfo: { name: "dsh-fleet", title: "DSH Fleet", version: PACKAGE_VERSION },
    capabilities: { experimentalApi: true },
  };
}

export interface CodexThreadParams {
  cwd?: string;
  model?: string;
  approvalPolicy: string;
  sandbox: string;
  config?: Record<string, unknown>;
}

export function codexThreadParams(options: { cwd?: string; model?: string; permissionMode?: string; effort?: string } = {}): CodexThreadParams {
  const mode = typeof options.permissionMode === "string" && options.permissionMode.length > 0 ? options.permissionMode : "auto";
  const params: CodexThreadParams =
    mode === "read-only"
      ? { approvalPolicy: "never", sandbox: "read-only" }
      : mode === "full-access"
        ? { approvalPolicy: "never", sandbox: "danger-full-access" }
        : { approvalPolicy: "on-request", sandbox: "workspace-write" };
  if (options.cwd !== undefined) params.cwd = options.cwd;
  if (typeof options.model === "string" && options.model.length > 0) params.model = options.model;
  // 思考深度走 thread config（0.180.0 schema：thread/start|resume 的 config 为自由映射，无顶层该参数）
  if (typeof options.effort === "string" && options.effort.length > 0) params.config = { model_reasoning_effort: options.effort };
  return params;
}

export function normalizeQuestions(list: unknown): Question[] {
  if (!Array.isArray(list)) return [];
  const questions: Question[] = [];
  list.forEach((raw: unknown, index: number) => {
    if (raw === null || typeof raw !== "object") return;
    const record = raw as Record<string, unknown>;
    const id = typeof record.id === "string" && record.id.length > 0 ? record.id : `q${String(index)}`;
    const question = typeof record.question === "string" ? record.question : "";
    const options = Array.isArray(record.options)
      ? (record.options as unknown[])
          .filter((option): option is Record<string, unknown> => option !== null && typeof option === "object")
          .map((option) => {
            const mapped: { label: string; description?: string } = {
              label: String(option.label ?? option.id ?? ""),
            };
            if (typeof option.description === "string" && option.description.length > 0) mapped.description = option.description;
            return mapped;
          })
      : [];
    const entry: Question = { id, question };
    if (typeof record.header === "string" && record.header.length > 0) entry.header = record.header;
    if (options.length > 0) entry.options = options;
    questions.push(entry);
  });
  return questions;
}

export function buildAnswers(questions: Question[], input: unknown): QuestionAnswers | undefined {
  if (input === null || typeof input !== "object" || Array.isArray(input)) return undefined;
  const record = input as Record<string, unknown>;
  const answers: QuestionAnswers = {};
  for (const question of questions) {
    const value = record[question.id];
    if (value === undefined) return undefined;
    const list = Array.isArray(value)
      ? (value as unknown[]).filter((item): item is string => typeof item === "string")
      : typeof value === "string"
        ? [value]
        : undefined;
    if (list === undefined) return undefined;
    answers[question.id] = { answers: list };
  }
  return answers;
}

export function reasoningText(item: Record<string, unknown>): string | undefined {
  if (typeof item.text === "string") return item.text;
  if (typeof item.summary === "string") return item.summary;
  if (Array.isArray(item.summary)) {
    return (item.summary as unknown[])
      .map((part) => {
        if (typeof part === "string") return part;
        if (part !== null && typeof part === "object" && typeof (part as Record<string, unknown>).text === "string") {
          return (part as { text: string }).text;
        }
        return "";
      })
      .filter((text) => text.length > 0)
      .join("\n");
  }
  return undefined;
}

export function toolStartMeta(item: Record<string, unknown>): Record<string, unknown> {
  const type = typeof item.type === "string" ? item.type : "unknown";
  if (type === "commandExecution") {
    const command = typeof item.command === "string" ? item.command : summarize(item.command);
    const meta: Record<string, unknown> = {
      toolName: type,
      title: firstLine(command, 80) || "command",
      status: "running",
    };
    if (command.length > 0) meta.input = truncate(command, 2000);
    return meta;
  }
  if (type === "mcpToolCall") {
    const title = [item.server, item.tool].filter((value) => typeof value === "string" && value.length > 0).join(".") || type;
    return { toolName: type, title, status: "running", input: summarize(item.arguments) };
  }
  if (type === "webSearch") {
    return { toolName: type, title: toolTitle("WebSearch", item), status: "running", input: summarize(item.query) };
  }
  if (type === "fileChange") {
    return { toolName: type, title: changedPathsTitle(item.changes) ?? type, status: "running", input: summarize(item.changes ?? item) };
  }
  return { toolName: type, title: type, status: "running", input: summarize(item) };
}

export function toolPatch(item: Record<string, unknown>): Record<string, unknown> {
  const type = typeof item.type === "string" ? item.type : "unknown";
  if (type === "commandExecution") {
    const failed = item.status === "failed" || (typeof item.exitCode === "number" && item.exitCode !== 0);
    const output = typeof item.aggregatedOutput === "string" ? item.aggregatedOutput : "";
    const patch: Record<string, unknown> = {
      status: failed ? "failed" : "done",
      output: truncate(output, MAX_OUTPUT),
    };
    if (typeof item.exitCode === "number") patch.exitCode = item.exitCode;
    return patch;
  }
  if (type === "mcpToolCall") {
    const failed = item.status === "failed" || item.error !== undefined;
    return { status: failed ? "failed" : "done", output: truncate(summarize(item.result ?? item.error ?? ""), MAX_OUTPUT) };
  }
  if (type === "fileChange") {
    return { status: item.status === "failed" ? "failed" : "done", output: truncate(summarize(item.changes ?? item), MAX_OUTPUT) };
  }
  const failed = item.status === "failed" || item.status === "declined" || item.error !== undefined;
  return { status: failed ? "failed" : "done", output: truncate(summarize(item.result ?? item.error ?? ""), MAX_OUTPUT) };
}
