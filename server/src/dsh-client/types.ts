export interface RpcRequest {
  type: "client-request";
  rpcId: string;
  method: string;
  payload: { args: unknown };
}

export interface RpcErrorShape {
  code: string;
  message: string;
  details?: unknown;
}

export type RpcResponse =
  | { type: "server-response"; rpcId: string; result: { ok: true; value: unknown } }
  | { type: "server-response"; rpcId: string; result: { ok: false; error: RpcErrorShape } };

export interface MuxOpenFrame {
  type: "open";
  streamId: string;
  endpoint: string;
  payload: { args: unknown };
}

export interface MuxCancelFrame {
  type: "cancel";
  streamId: string;
}

export type MuxClientFrame = MuxOpenFrame | MuxCancelFrame;

export type MuxServerFrame =
  | { type: "item"; streamId: string; value: unknown }
  | { type: "error"; streamId: string; error: RpcErrorShape }
  | { type: "end"; streamId: string };

export interface SessionEvent {
  type: string;
  seq: number;
  time: number;
  data: unknown;
}

export interface SessionRecord {
  type: "event";
  event: SessionEvent;
}

export interface AssistantStreamFrame {
  type: "start" | "chunk" | "end";
  [key: string]: unknown;
}

export type FollowValue =
  | { type: "snapshot"; [key: string]: unknown }
  | { type: "event"; seq: number; event: SessionEvent }
  | { type: "assistant-stream"; frame: AssistantStreamFrame };

export interface ModelsCatalog {
  default?: { provider: string; model: string; reasoningEffort?: string };
  routableProviders?: string[];
  groups: unknown[];
  failures: unknown[];
}

// session/list 的条目（0.3.0-rc.4 实证）：title 在 projections.values 下，可能为 null
export interface EngineSessionItem {
  sessionId: string;
  cwd?: string;
  running?: boolean;
  projections?: { values?: { title?: string | null } };
}

// workspace/follow 流帧：首帧 baseline 带全量集合，之后每次变更推对应集合的全量（pinned 帧 pinnedSessionIds、archived 帧 archivedSessionIds）
export type WorkspaceFrame =
  | { type: "baseline"; value: { archivedSessionIds?: unknown; pinnedSessionIds?: unknown } }
  | { type: "pinned" | "archived"; archivedSessionIds?: unknown; pinnedSessionIds?: unknown };

export interface SkillEntry {
  name: string;
  description: string;
  whenToUse?: string;
  path?: string;
  modelInvocable: boolean;
}

export type McpManagedServerStatus =
  | { state: "connected"; toolCount: number; connectedAt: number }
  | { state: "connecting"; attempt: number }
  | { state: "reconnecting"; attempt: number; maxAttempts: number; nextRetryAtMs: number; lastError: string }
  | { state: "waiting-authorization"; reason: string; lastError: string }
  | { state: "waiting-credentials"; lastError: string }
  | { state: "closed"; result: { closeConfirmed: boolean; cleanupError?: string } }
  | { state: "disabled" }
  | { state: "failed"; reason: "load" | "cleanup" | "gave-up" | "reconnect-disabled" | "unclosed-generation"; lastError?: string };

export interface McpManagedServerView {
  name: string;
  configured: boolean;
  status: McpManagedServerStatus;
  authorization?: { phase: string; authorizationUrl?: string; lastError?: string };
}

export interface McpProbeResult {
  ok: boolean;
  stage?: "connect" | "list";
  serverInfo?: { name: string; version: string };
  toolNames?: string[];
  truncated?: boolean;
  message?: string;
  durationMs: number;
  closeConfirmed: boolean;
  cleanupError?: string;
}

export type SettingsPathOp =
  | { op: "set"; path: string[]; value: unknown }
  | { op: "unset"; path: string[] };

export interface SettingsNamespaceView {
  ns: string;
  applies: string;
  revision: number;
  autoGenerate?: boolean;
  schema?: unknown;
  value: unknown;
  base?: unknown;
  user?: unknown;
  secrets: unknown[];
}

export interface SettingsDescribeValue {
  writable: boolean;
  hasDocument: boolean;
  namespaces: SettingsNamespaceView[];
}
