import type { ApprovalOption } from "../types.js";
import { firstDiffBlock } from "../diff.js";
import { summarize, truncate } from "../text.js";

export const MAX_TEXT = 20000;
export const MAX_OUTPUT = 8000;

export function mapAcpStatus(status: unknown): "running" | "done" | "failed" | undefined {
  if (status === "pending" || status === "in_progress") return "running";
  if (status === "completed") return "done";
  if (status === "failed") return "failed";
  return undefined;
}

export function extractText(content: unknown): string {
  if (typeof content === "string") return content;
  if (content !== null && typeof content === "object" && typeof (content as Record<string, unknown>).text === "string") {
    return (content as { text: string }).text;
  }
  return "";
}

export function summarizeAcpContent(content: unknown): string {
  if (content === undefined || content === null) return "";
  if (typeof content === "string") return content;
  if (Array.isArray(content)) {
    return content.filter((item) => item !== null && item !== undefined).map(summarizeAcpContent).join("\n");
  }
  if (typeof content === "object") {
    const record = content as Record<string, unknown>;
    if (typeof record.text === "string") return record.text;
    if (record.content !== undefined) return summarizeAcpContent(record.content);
    if (record.type === "diff" && typeof record.path === "string") return `diff ${record.path}`;
    return summarize(content);
  }
  return String(content);
}

export function normalizePermissionOptions(options: unknown): ApprovalOption[] {
  if (!Array.isArray(options)) return [];
  return (options as unknown[])
    .filter(
      (option): option is Record<string, unknown> =>
        option !== null && typeof option === "object" &&
        typeof (option as Record<string, unknown>).optionId === "string" &&
        ((option as Record<string, unknown>).optionId as string).length > 0,
    )
    .map((option) => ({
      id: option.optionId as string,
      label: typeof option.name === "string" && option.name.length > 0 ? option.name : (option.optionId as string),
      kind: typeof option.kind === "string" && option.kind.length > 0 ? option.kind : "allow_once",
    }));
}

export interface AcpToolCallStart {
  toolCallId: string;
  meta: Record<string, unknown>;
}

export function toolCallStart(update: Record<string, unknown>): AcpToolCallStart | undefined {
  const toolCallId = typeof update.toolCallId === "string" ? update.toolCallId : "";
  if (toolCallId.length === 0) return undefined;
  const title =
    typeof update.title === "string" && update.title.length > 0 ? update.title : typeof update.kind === "string" ? update.kind : "tool";
  const meta: Record<string, unknown> = {
    toolName: typeof update.kind === "string" && update.kind.length > 0 ? update.kind : "tool",
    title,
    status: mapAcpStatus(update.status) ?? "running",
  };
  if (update.rawInput !== undefined) meta.input = summarize(update.rawInput);
  return { toolCallId, meta };
}

export interface AcpToolCallPatch {
  toolCallId: string;
  status: "running" | "done" | "failed" | undefined;
  patch: Record<string, unknown>;
}

export function toolCallPatch(update: Record<string, unknown>): AcpToolCallPatch | undefined {
  const toolCallId = typeof update.toolCallId === "string" ? update.toolCallId : "";
  if (toolCallId.length === 0) return undefined;
  const status = mapAcpStatus(update.status);
  const output = summarizeAcpContent(update.content ?? update.rawOutput);
  const patch: Record<string, unknown> = {};
  if (status !== undefined) patch.status = status;
  if (typeof update.title === "string" && update.title.length > 0) patch.title = update.title;
  if (output.length > 0) patch.output = truncate(output, MAX_OUTPUT);
  const diff = firstDiffBlock(update.content);
  if (diff !== undefined) patch.diff = diff;
  if (Object.keys(patch).length === 0) return undefined;
  return { toolCallId, status, patch };
}
