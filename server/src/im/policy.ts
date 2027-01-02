import { AGENT_KINDS, AGENT_KIND_SPECS, kindSpec } from "../agents/kinds.js";
import type { AgentKind, ConversationRecord } from "../agents/types.js";

// 由各 kind 规格派生：禁止经 IM 绑定或发指令的提权档（如 bypassPermissions / full-access）
const IM_FORBIDDEN_MODES = new Set(AGENT_KINDS.flatMap((kind) => AGENT_KIND_SPECS[kind].imPolicy.forbiddenModes));

export function imPermissionProblem(conversation: ConversationRecord): string | undefined {
  const mode = conversation.permissionMode;
  if (mode === undefined || !IM_FORBIDDEN_MODES.has(mode)) return undefined;
  return `该对话的权限模式为 ${mode}，IM 通道不允许绑定或发送`;
}

// 绑定时把「跟随 Agent 默认」显式落成 kind 表声明的安全档位（imPolicy.safeMode）
export function safePermissionMode(kind: AgentKind): string | undefined {
  return kindSpec(kind).imPolicy.safeMode;
}
