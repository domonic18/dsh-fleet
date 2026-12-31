import { kindSpec } from "../agents/kinds.js";
import type { AgentKind, ConversationRecord } from "../agents/types.js";

// IM 是远程执行入口：这两个档位跳过全部审批，不允许经 IM 绑定或发指令
const BYPASS_MODES = new Set(["bypassPermissions", "full-access"]);

export function imPermissionProblem(conversation: ConversationRecord): string | undefined {
  const mode = conversation.permissionMode;
  if (mode === undefined || !BYPASS_MODES.has(mode)) return undefined;
  return `该对话的权限模式为 ${mode}，IM 通道不允许绑定或发送`;
}

// 绑定时把「跟随 Agent 默认」显式落成安全档位：默认可能指向提权模式，不能落到 IM 通道上
export function safePermissionMode(kind: AgentKind): string | undefined {
  const spec = kindSpec(kind);
  if (spec.permissionModes.length === 0) return undefined;
  return spec.permissionModes.includes("default") ? "default" : "auto";
}
