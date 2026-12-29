import type { AgentKind, ConversationRecord } from "./types.js";

function pushIf(args: string[], flag: string, value: string | undefined): void {
  if (typeof value === "string" && value.length > 0) args.push(flag, value);
}

export function buildDriverArgs(kind: AgentKind, entry: { args: string[] } | undefined, conversation: Partial<ConversationRecord> = {}): string[] {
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
    if (kind === "claude-code") args.push("--permission-prompt-tool", "stdio");
    pushIf(args, "--permission-mode", conversation.permissionMode);
    pushIf(args, "--model", conversation.model);
    if (kind === "claude-code") pushIf(args, "--effort", conversation.effort);
    pushIf(args, "--resume", conversation.agentSessionRef);
    return args;
  }
  if (kind === "codex") return [...base, "app-server"];
  return base;
}
