import type { IncomingMessage } from "node:http";
import { isRecord } from "../shared/json.js";
import { HttpError } from "./errors.js";

export const BODY_LIMIT_BYTES = 1_000_000;

// limitBytes：附件上传等大体积路由按需放宽，默认 1MB。返回原文，代理层转发时不必再解析一遍
export async function readBodyText(request: IncomingMessage, limitBytes: number = BODY_LIMIT_BYTES): Promise<string> {
  const contentType = String(request.headers["content-type"] ?? "");
  if (!contentType.toLowerCase().startsWith("application/json")) {
    throw new HttpError(415, "请求须为 application/json");
  }
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = chunk as Buffer;
    size += buffer.length;
    if (size > limitBytes) {
      throw new HttpError(413, "请求体过大");
    }
    chunks.push(buffer);
  }
  return Buffer.concat(chunks).toString("utf8");
}

export function parseJsonObject(text: string): Record<string, unknown> {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new HttpError(400, "请求体不是合法 JSON");
  }
  if (!isRecord(parsed)) {
    throw new HttpError(400, "请求体须为 JSON 对象");
  }
  return parsed;
}

// limitBytes：附件上传等大体积路由按需放宽，默认 1MB
export async function readJsonBody(request: IncomingMessage, limitBytes: number = BODY_LIMIT_BYTES): Promise<Record<string, unknown>> {
  return parseJsonObject(await readBodyText(request, limitBytes));
}

export function requireString(record: Record<string, unknown>, key: string): string {
  const value = record[key];
  if (typeof value !== "string" || value.length === 0) {
    throw new HttpError(400, `缺少参数：${key}`);
  }
  return value;
}

export type ValueReader<T> = (value: unknown, key: string) => T | undefined;

export const stringValue: ValueReader<string> = (value, key) => {
  if (value === undefined) return undefined;
  if (typeof value !== "string") throw new HttpError(400, `参数须为字符串：${key}`);
  return value;
};

export const boolValue: ValueReader<boolean> = (value, key) => {
  if (value === undefined) return undefined;
  if (typeof value !== "boolean") throw new HttpError(400, `参数须为布尔：${key}`);
  return value;
};

export function optionalString(record: Record<string, unknown>, key: string): string | undefined {
  return stringValue(record[key], key);
}

export function optionalStringArray(record: Record<string, unknown>, key: string): string[] | undefined {
  const value = record[key];
  if (value === undefined) {
    return undefined;
  }
  if (!Array.isArray(value) || value.some((item) => typeof item !== "string")) {
    throw new HttpError(400, `参数须为字符串数组：${key}`);
  }
  return value as string[];
}

export function requireBool(record: Record<string, unknown>, key: string): boolean {
  const value = record[key];
  if (typeof value !== "boolean") {
    throw new HttpError(400, `参数须为布尔：${key}`);
  }
  return value;
}

export function optionalBool(record: Record<string, unknown>, key: string): boolean | undefined {
  return boolValue(record[key], key);
}

// 可选字段收集：读不出值（undefined）的键不带，类型不对照旧 400
export function optionalFields<T extends object>(record: Record<string, unknown>, fields: { [K in keyof T]: ValueReader<NonNullable<T[K]>> }): T {
  const out = {} as T;
  for (const key of Object.keys(fields) as (keyof T)[]) {
    const value = fields[key](record[String(key)], String(key));
    if (value !== undefined) out[key] = value;
  }
  return out;
}

export const numberValue: ValueReader<number> = (value, key) => {
  if (value === undefined) return undefined;
  if (typeof value !== "number" || !Number.isFinite(value)) throw new HttpError(400, `参数须为数字：${key}`);
  return value;
};

export function enumValue<T extends string>(allowed: readonly T[]): ValueReader<T> {
  return (value, key) => {
    if (value === undefined) return undefined;
    if (typeof value !== "string" || !allowed.includes(value as T)) throw new HttpError(400, `参数取值无效：${key}`);
    return value as T;
  };
}
