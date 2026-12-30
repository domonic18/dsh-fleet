import { firstLine, truncate } from "./text.js";

export const MAX_TOOL_TITLE = 100;

// 常见工具取最有辨识度的入参做标题；表里没有的工具按通用键找（MCP 工具常用 path / query），都没有回落工具名
const TITLE_KEYS: Readonly<Record<string, readonly string[]>> = {
  Bash: ["command"],
  Read: ["file_path"],
  Write: ["file_path"],
  Edit: ["file_path"],
  MultiEdit: ["file_path"],
  NotebookEdit: ["notebook_path"],
  Glob: ["pattern"],
  Grep: ["pattern"],
  WebSearch: ["query"],
  WebFetch: ["url"],
};
const COMMON_KEYS = ["file_path", "path", "command", "query", "url", "pattern"];

export function toolTitle(toolName: string, input: unknown): string {
  if (input === null || typeof input !== "object") return toolName;
  const record = input as Record<string, unknown>;
  for (const key of TITLE_KEYS[toolName] ?? COMMON_KEYS) {
    const value = record[key];
    if (typeof value === "string" && value.trim().length > 0) return firstLine(value, MAX_TOOL_TITLE);
  }
  return toolName;
}

// 变更类条目（如 codex fileChange）：标题列出被改的文件，按出现序
export function changedPathsTitle(changes: unknown): string | undefined {
  const paths = (Array.isArray(changes) ? changes : []).flatMap((raw) => {
    const path = raw !== null && typeof raw === "object" ? (raw as Record<string, unknown>).path : undefined;
    return typeof path === "string" && path.length > 0 ? [path] : [];
  });
  return paths.length === 0 ? undefined : truncate(paths.join(", "), MAX_TOOL_TITLE);
}
