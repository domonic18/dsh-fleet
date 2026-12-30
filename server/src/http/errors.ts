import type { ServerResponse } from "node:http";

const JSON_HEADERS = { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" } as const;

export class HttpError extends Error {
  constructor(
    readonly status: number,
    message: string,
    options?: ErrorOptions,
  ) {
    super(message, options);
  }
}

export interface ResultLike {
  ok: boolean;
  error?: string | undefined;
  notFound?: boolean | undefined;
  conflict?: boolean | undefined;
}

export function sendJson(response: ServerResponse, status: number, body: unknown): void {
  response.writeHead(status, JSON_HEADERS);
  response.end(JSON.stringify(body));
}

// 二进制响应（附件）：类型以服务端魔数嗅探为准，nosniff 防浏览器自行猜型
export function sendBinary(response: ServerResponse, body: Buffer, contentType: string, extraHeaders: Record<string, string> = {}): void {
  response.writeHead(200, {
    "content-type": contentType,
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
    "content-length": body.length,
    ...extraHeaders,
  });
  response.end(body);
}

export function fail(response: ServerResponse, status: number, message: string): void {
  sendJson(response, status, { ok: false, error: message });
}

export function sendResult(response: ServerResponse, result: ResultLike): void {
  if (result.ok) {
    sendJson(response, 200, result);
    return;
  }
  const status = result.notFound === true ? 404 : result.conflict === true ? 409 : 400;
  fail(response, status, result.error ?? "操作失败");
}
