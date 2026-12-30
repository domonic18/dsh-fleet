import type { AgentKind, ConversationRecord } from "./types.js";

function pushIf(args: string[], flag: string, value: string | undefined): void {
  if (typeof value === "string" && value.length > 0) args.push(flag, value);
}

export interface DriverArgsOptions {
  // 工作区之外 CLI 也能访问的目录（本对话的附件暂存目录）
  extraDirs?: readonly string[];
}

export function buildDriverArgs(
  kind: AgentKind,
  entry: { args: string[] } | undefined,
  conversation: Partial<ConversationRecord> = {},
  options: DriverArgsOptions = {},
): string[] {
  const base = Array.isArray(entry?.args) ? [...entry.args] : [];
  if (kind === "claude-code" || kind === "workbuddy") {
    const args = [
      ...base,
      "-p",
      "--verbose",
      "--input-format",
      "stream-json",
      "--output-format",
      "stream-json",
      "--include-partial-messages",
    ];
    if (kind === "claude-code") {
      args.push("--permission-prompt-tool", "stdio");
      // 文本附件是路径引用，CLI 得自己读暂存目录（工作区之外）：加进可访问目录，默认权限下读附件不再弹审批
      for (const dir of options.extraDirs ?? []) pushIf(args, "--add-dir", dir);
    }
    pushIf(args, "--permission-mode", conversation.permissionMode);
    pushIf(args, "--model", conversation.model);
    if (kind === "claude-code") pushIf(args, "--effort", conversation.effort);
    pushIf(args, "--resume", conversation.agentSessionRef);
    return args;
  }
  if (kind === "codex") return [...base, "app-server"];
  return base;
}
