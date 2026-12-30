import type { ApprovalOption } from "../types.js";
import { summarize, truncate } from "../text.js";
import { MAX_OUTPUT } from "./shared.js";

export const APPROVAL_OPTIONS: ApprovalOption[] = [
  { id: "allow", label: "允许", kind: "allow_once" },
  { id: "deny", label: "拒绝", kind: "deny" },
];

export function blockKey(index: number): string {
  return `b${String(index)}`;
}

export function summarizeToolResult(content: unknown): string {
  if (typeof content === "string") return truncate(content, MAX_OUTPUT);
  if (Array.isArray(content)) {
    const parts: string[] = [];
    for (const part of content) {
      if (typeof part === "string") parts.push(part);
      else if (part !== null && typeof part === "object" && (part as Record<string, unknown>).type === "text" && typeof (part as Record<string, unknown>).text === "string") {
        parts.push((part as { text: string }).text);
      } else if (part !== null && typeof part === "object" && typeof (part as Record<string, unknown>).type === "string") {
        parts.push(`[${(part as Record<string, unknown>).type}]`);
      }
    }
    return truncate(parts.join("\n"), MAX_OUTPUT);
  }
  return truncate(summarize(content), MAX_OUTPUT);
}
