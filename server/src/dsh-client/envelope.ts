import { randomUUID } from "node:crypto";
import type { RpcRequest, RpcResponse } from "./types.js";

export class DshRpcError extends Error {
  readonly code: string;
  readonly details: unknown;

  constructor(code: string, message: string, details: unknown) {
    super(`${code}: ${message}`);
    this.name = "DshRpcError";
    this.code = code;
    this.details = details;
  }
}

export function encodeRequest(method: string, args: unknown): RpcRequest {
  return { type: "client-request", rpcId: randomUUID(), method, payload: { args } };
}

export function decodeResponse(text: string): { value: unknown } {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new DshRpcError("client/bad-response", "响应不是合法 JSON", text.slice(0, 200));
  }
  const response = parsed as Partial<RpcResponse>;
  if (response.type !== "server-response" || response.result === undefined) {
    throw new DshRpcError("client/bad-response", "响应信封形状不符", parsed);
  }
  if (response.result.ok === false) {
    const { code, message, details } = response.result.error;
    throw new DshRpcError(code, message, details);
  }
  return { value: response.result.value };
}
