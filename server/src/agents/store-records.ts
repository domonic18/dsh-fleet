import { createHash } from "node:crypto";
import { AGENT_KINDS } from "./config.js";
import { isSafeId } from "./ids.js";
import { normalizeWorkspacePath } from "./paths.js";
import { NATIVE_UUID_RING_MAX } from "./types/conversation.js";

const HEX64 = /^[0-9a-f]{64}$/;
const ISO_MS = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/;
const CONVERSATION_STATUSES = new Set(["idle", "running", "error"]);
export const EVENT_TYPES = ["user-message", "turn-start", "turn-end", "item-start", "item-update", "item-final"];
const EVENT_TYPE_SET = new Set(EVENT_TYPES);
const WORKSPACE_KEYS = new Set(["id", "path", "name", "addedAt", "pinned", "group", "avatarIcon", "avatarColor"]);
const CONVERSATION_KEYS = new Set([
  "id",
  "workspaceId",
  "agentId",
  "kind",
  "title",
  "createdAt",
  "updatedAt",
  "status",
  "agentSessionRef",
  "model",
  "permissionMode",
  "effort",
  "resolvedModel",
  "pinned",
  "deletedAt",
  "lastSeenAt",
  "queued",
  "preview",
  "nativeSource",
]);
const TRANSCRIPT_KEYS = new Set(["conversationId", "seq", "at", "event"]);

export function isCount(value: unknown): boolean {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}

function isName(value: unknown): boolean {
  return typeof value === "string" && value.length > 0;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isIsoMs(value: unknown): boolean {
  return typeof value === "string" && ISO_MS.test(value);
}

// 出处对象：四个必填字段（senderName 可缺省）都须是字符串，混进别的类型就不认
function isOriginDetail(value: unknown): boolean {
  if (!isRecord(value)) return false;
  if (!["channel", "senderId", "chatId", "messageId"].every((key) => typeof value[key] === "string")) return false;
  return Object.values(value).every((field) => typeof field === "string");
}

export function workspaceId(path: string): string {
  return createHash("sha256").update(`dsh-fleet\nworkspace\n${path}`).digest("hex");
}

// key 同时是 store-fs 的相对路径，先校验字符集防路径穿越
export function transcriptKey(conversationId: string, seq: number): string {
  if (!isSafeId(conversationId)) throw new Error("conversationId 不合法");
  return `${conversationId}/${String(seq).padStart(10, "0")}`;
}

export function workspaceName(path: string): string {
  const trimmed = path.length > 1 && path.endsWith("/") ? path.slice(0, -1) : path;
  const index = trimmed.lastIndexOf("/");
  if (index < 0 || index === trimmed.length - 1) return trimmed || "/";
  return trimmed.slice(index + 1) || "/";
}

export function workspaceProblems(record: unknown): string[] {
  if (!isRecord(record)) return ["工作区记录不是对象"];
  const problems: string[] = [];
  if (typeof record.id !== "string" || !HEX64.test(record.id)) problems.push("id 须为 64 位 hex");
  if (typeof record.path !== "string" || normalizeWorkspacePath(record.path) !== record.path) {
    problems.push("path 须为规范化绝对路径");
  }
  if (!isName(record.name)) problems.push("name 须为非空字符串");
  if (!isIsoMs(record.addedAt)) problems.push("addedAt 须为 ISO 毫秒时间");
  if (record.pinned !== undefined && typeof record.pinned !== "boolean") problems.push("pinned 须为布尔");
  if (record.group !== undefined && !isName(record.group)) problems.push("group 须为非空字符串");
  for (const key of ["avatarIcon", "avatarColor"]) {
    if (record[key] !== undefined && !isName(record[key])) problems.push(`${key} 须为非空字符串`);
  }
  for (const key of Object.keys(record)) {
    if (!WORKSPACE_KEYS.has(key)) problems.push(`未知字段 ${key}`);
  }
  return problems;
}

function nativeSourceProblems(value: unknown): string[] {
  if (!isRecord(value)) return ["nativeSource 须为对象"];
  const problems: string[] = [];
  if (!isName(value.path)) problems.push("nativeSource.path 须为非空字符串");
  if (!isCount(value.offset)) problems.push("nativeSource.offset 须为非负整数");
  if (!Array.isArray(value.uuids) || value.uuids.length > NATIVE_UUID_RING_MAX || value.uuids.some((id) => !isName(id))) {
    problems.push("nativeSource.uuids 须为不超过 200 个非空字符串的数组");
  }
  if (value.openTurn !== undefined && typeof value.openTurn !== "boolean") problems.push("nativeSource.openTurn 须为布尔");
  if (value.openTools !== undefined && (!Array.isArray(value.openTools) || value.openTools.some((id) => !isName(id)))) {
    problems.push("nativeSource.openTools 须为非空字符串数组");
  }
  for (const key of Object.keys(value)) {
    if (!["path", "offset", "uuids", "openTurn", "openTools"].includes(key)) problems.push(`nativeSource 未知字段 ${key}`);
  }
  return problems;
}

export function conversationProblems(record: unknown): string[] {
  if (!isRecord(record)) return ["对话记录不是对象"];
  const problems: string[] = [];
  if (!isSafeId(record.id)) problems.push("id 须为安全标识符（字母数字、-、_，不超过 64 字符）");
  if (typeof record.workspaceId !== "string" || !HEX64.test(record.workspaceId)) problems.push("workspaceId 须为 64 位 hex");
  if (!isName(record.agentId)) problems.push("agentId 须为非空字符串");
  if (typeof record.kind !== "string" || !(AGENT_KINDS as readonly string[]).includes(record.kind)) problems.push("kind 不合法");
  if (typeof record.title !== "string") problems.push("title 须为字符串");
  if (!isIsoMs(record.createdAt)) problems.push("createdAt 须为 ISO 毫秒时间");
  if (!isIsoMs(record.updatedAt)) problems.push("updatedAt 须为 ISO 毫秒时间");
  if (typeof record.status !== "string" || !CONVERSATION_STATUSES.has(record.status)) problems.push("status 不合法");
  for (const key of ["agentSessionRef", "model", "permissionMode", "effort", "resolvedModel"]) {
    if (record[key] !== undefined && !isName(record[key])) problems.push(`${key} 须为非空字符串`);
  }
  if (record.pinned !== undefined && typeof record.pinned !== "boolean") problems.push("pinned 须为布尔");
  if (record.deletedAt !== undefined && !isIsoMs(record.deletedAt)) problems.push("deletedAt 须为 ISO 毫秒时间");
  if (record.lastSeenAt !== undefined && !isIsoMs(record.lastSeenAt)) problems.push("lastSeenAt 须为 ISO 毫秒时间");
  if (record.nativeSource !== undefined) problems.push(...nativeSourceProblems(record.nativeSource));
  if (record.queued !== undefined) problems.push(...queuedProblems(record.queued));
  if (record.preview !== undefined && typeof record.preview !== "string") problems.push("preview 须为字符串");
  for (const key of Object.keys(record)) {
    if (!CONVERSATION_KEYS.has(key)) problems.push(`未知字段 ${key}`);
  }
  return problems;
}

function queuedProblems(value: unknown): string[] {
  if (!Array.isArray(value)) return ["queued 须为数组"];
  const problems: string[] = [];
  for (const item of value) {
    if (!isRecord(item)) {
      problems.push("queued 项须为对象");
      continue;
    }
    if (typeof item.text !== "string") problems.push("queued.text 须为字符串");
    if (item.attachmentIds !== undefined) {
      const ids = item.attachmentIds;
      if (!Array.isArray(ids) || ids.some((id) => typeof id !== "string" || id.length === 0)) {
        problems.push("queued.attachmentIds 须为字符串数组");
      }
    }
    if (item.origin !== undefined && typeof item.origin !== "string") problems.push("queued.origin 须为字符串");
    if (item.originDetail !== undefined && !isOriginDetail(item.originDetail)) problems.push("queued.originDetail 字段须为字符串");
    for (const key of Object.keys(item)) {
      if (key !== "text" && key !== "attachmentIds" && key !== "origin" && key !== "originDetail") problems.push(`queued 未知字段 ${key}`);
    }
  }
  return problems;
}

export function transcriptProblems(record: unknown): string[] {
  if (!isRecord(record)) return ["事件记录不是对象"];
  const problems: string[] = [];
  if (!isName(record.conversationId)) problems.push("conversationId 须为非空字符串");
  if (!isCount(record.seq)) problems.push("seq 须为非负整数");
  if (!isIsoMs(record.at)) problems.push("at 须为 ISO 毫秒时间");
  const event = record.event;
  if (!isRecord(event)) problems.push("event 须为对象");
  else if (typeof event.type !== "string" || !EVENT_TYPE_SET.has(event.type)) problems.push("event.type 不合法");
  for (const key of Object.keys(record)) {
    if (!TRANSCRIPT_KEYS.has(key)) problems.push(`未知字段 ${key}`);
  }
  return problems;
}
