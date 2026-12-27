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
