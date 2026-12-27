export type JsonMessage = Record<string, unknown>;

export type ClassifiedMessage =
  | { kind: "other" }
  | { kind: "request"; id: unknown; method: string; params: unknown }
  | { kind: "notification"; method: string; params: unknown }
  | { kind: "response"; id: unknown; result: unknown; error: unknown };

export function parseJsonLine(line: string): JsonMessage | undefined {
  if (typeof line !== "string") return undefined;
  const trimmed = line.trim();
  if (trimmed.length === 0) return undefined;
  try {
    const value: unknown = JSON.parse(trimmed);
    return value !== null && typeof value === "object" && !Array.isArray(value) ? (value as JsonMessage) : undefined;
  } catch {
    return undefined;
  }
}

export function classifyMessage(message: JsonMessage): ClassifiedMessage {
  const hasId = Object.prototype.hasOwnProperty.call(message, "id") && message.id !== null && message.id !== undefined;
  if (typeof message.method === "string") {
    return hasId
      ? { kind: "request", id: message.id, method: message.method, params: message.params }
      : { kind: "notification", method: message.method, params: message.params };
  }
  if (hasId && (Object.prototype.hasOwnProperty.call(message, "result") || message.error !== undefined)) {
    return { kind: "response", id: message.id, result: message.result, error: message.error };
  }
  return { kind: "other" };
}

export function request(id: number, method: string, params?: unknown): string {
  const message: Record<string, unknown> = { jsonrpc: "2.0", id, method };
  if (params !== undefined) message.params = params;
  return JSON.stringify(message);
}

export function notification(method: string, params?: unknown): string {
  const message: Record<string, unknown> = { jsonrpc: "2.0", method };
  if (params !== undefined) message.params = params;
  return JSON.stringify(message);
}

export function successResponse(id: unknown, result: unknown): string {
  return JSON.stringify({ jsonrpc: "2.0", id, result: result ?? {} });
}

export function errorResponse(id: unknown, code: number, message: string): string {
  return JSON.stringify({ jsonrpc: "2.0", id, error: { code, message } });
}

export function rpcErrorMessage(error: unknown): string {
  if (error === null || typeof error !== "object") return "未知错误";
  const record = error as Record<string, unknown>;
  const message = typeof record.message === "string" && record.message.length > 0 ? record.message : "未知错误";
  const code = typeof record.code === "number" ? ` (code=${String(record.code)})` : "";
  return `${message}${code}`;
}
