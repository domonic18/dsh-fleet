import type { AgentKind } from "./agent.js";
import type { Result } from "./result.js";
import type { UserMessageOrigin, UserMessageOriginDetail } from "./transcript.js";

export type ConversationStatus = "idle" | "running" | "error";

export interface QueuedPrompt {
  text: string;
  attachmentIds?: string[];
  origin?: UserMessageOrigin;
  originDetail?: UserMessageOriginDetail;
}

export const NATIVE_UUID_RING_MAX = 200;

// 已导入的 Claude 原生会话来源与增量同步水位（offset 字节偏移 + 最近源 uuid 环防重复导入）
export interface NativeSourceMeta {
  path: string;
  offset: number;
  uuids: string[];
  openTurn?: boolean;
  openTools?: string[];
}

export interface ConversationRecord {
  id: string;
  workspaceId: string;
  agentId: string;
  kind: AgentKind;
  title: string;
  createdAt: string;
  updatedAt: string;
  status: ConversationStatus;
  agentSessionRef?: string;
  model?: string;
  permissionMode?: string;
  effort?: string;
  resolvedModel?: string;
  pinned?: boolean;
  deletedAt?: string;
  // 最近一次被打开（SSE 订阅）时已达的 updatedAt；缺省 = 从未标记（升级前的旧记录不算未读）
  lastSeenAt?: string;
  // 运行中排队的后续消息：回合收尾自动续跑，取消清空，服务重启清空
  queued?: QueuedPrompt[];
  // 列表预览：最近一条消息折叠空白截断后的文本（user-message 写入用户消息，turn-end 取回合最新正文）
  preview?: string;
  nativeSource?: NativeSourceMeta;
}

export interface CreateConversationInput {
  workspaceId: string;
  agentId: string;
  model?: string;
  permissionMode?: string;
  effort?: string;
}

export interface ConfigureConversationInput {
  model?: string;
  permissionMode?: string;
  effort?: string;
}

export type ConversationResult = Result<{ conversation: ConversationRecord }>;
