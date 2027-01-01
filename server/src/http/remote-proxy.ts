import { posix } from "node:path";
import { PassThrough } from "node:stream";
import type { IncomingMessage, ServerResponse } from "node:http";
import { ATTACHMENT_LIMITS } from "../agents/attachments.js";
import { ChannelError } from "../devices/channel.js";
import type { DeviceChannel } from "../devices/channel.js";
import type { DeviceManager } from "../devices/manager.js";
import type { RemoteState } from "../devices/remote-state.js";
import { scopeConversation, scopeWorkspace } from "../devices/remote-state.js";
import { unscopeId } from "../devices/scoped-id.js";
import type { DeviceView } from "../devices/types.js";
import { BODY_LIMIT_BYTES, parseJsonObject, readBodyText } from "./body.js";
import { HttpError, sendJson } from "./errors.js";
import type { RouteHandler } from "./route.js";

const ID_FIELDS = ["conversationId", "workspaceId", "agentId"] as const;
// `id` 的含义按路由而异：机器人 / 工作区是实体 id（带设备前缀），附件是设备内局部 id（不带）
export const ENTITY_ID_ROUTES = new Set([
  "POST /api/agents/workspace/remove",
  "POST /api/agents/workspace/update",
  "GET /api/agents/workspace/memory",
  "POST /api/agents/workspace/memory/write",
  "POST /api/agents/directory/save",
  "POST /api/agents/directory/remove",
]);
const READONLY_DIRECTORY = new Set(["/api/agents/directory/save", "/api/agents/directory/remove", "/api/agents/install/start"]);
// 转发请求的套接字空闲超时：远端 git / 大目录树可能跑上几秒，healthz 轮询用的 5s 默认值不够
const FORWARD_TIMEOUT_MS = 60_000;

interface Unscoped {
  deviceId: string | undefined;
  changed: boolean;
}

// 去前缀并核对归属：带前缀的字段必须同属一台设备，且不能与不带前缀的本机 id 混用
//（否则「远端工作区 + 本机 Agent」会在远端按同名 Agent 建出对话）
function unscopeFields(fields: readonly string[], record: Record<string, unknown>): Unscoped {
  const owners = new Set<string>();
  let local = false;
  let changed = false;
  for (const key of fields) {
    const value = record[key];
    if (typeof value !== "string" || value.length === 0) continue;
    const scoped = unscopeId(value);
    if (scoped.deviceId === undefined) local = true;
    else owners.add(scoped.deviceId);
    if (scoped.localId !== value) {
      record[key] = scoped.localId;
      changed = true;
    }
  }
  if (owners.size > 1 || (local && owners.size > 0)) throw new HttpError(400, "请求里的 id 不属于同一台设备");
  return { deviceId: owners.values().next().value, changed };
}

function scopedFields(method: string, pathname: string): readonly string[] {
  return ENTITY_ID_ROUTES.has(`${method} ${pathname}`) ? [...ID_FIELDS, "id"] : ID_FIELDS;
}

function unscopeBody(method: string, pathname: string, body: Record<string, unknown>): Unscoped & { body: Record<string, unknown> } {
  const result = { ...body };
  // 归属字段是代理自己的协议，不转发给远端；带过这些字段就不能再转发原文
  const stripped = "deviceId" in result || "localOnly" in result;
  delete result.deviceId;
  delete result.localOnly;
  const unscoped = unscopeFields(scopedFields(method, pathname), result);
  return { deviceId: unscoped.deviceId, changed: stripped || unscoped.changed, body: result };
}

function unscopeQuery(method: string, pathname: string, query: URLSearchParams): Unscoped & { params: URLSearchParams } {
  const params = new URLSearchParams(query);
  params.delete("deviceId");
  params.delete("localOnly");
  const fields = scopedFields(method, pathname);
  const record: Record<string, unknown> = {};
  for (const key of fields) {
    const value = params.get(key);
    if (value !== null) record[key] = value;
  }
  const unscoped = unscopeFields(fields, record);
  for (const key of Object.keys(record)) params.set(key, record[key] as string);
  return { ...unscoped, params };
}

function replayRequest(raw: string, original: IncomingMessage): IncomingMessage {
  const stream = new PassThrough();
  stream.end(raw);
  // 本地路由按「方法 + 路径」查表：回放必须带上 method 与 url，不只是 body 与 headers
  Object.assign(stream, { headers: original.headers, method: original.method, url: original.url });
  return stream as unknown as IncomingMessage;
}

export interface RemoteProxyOptions {
  devices: DeviceManager;
  remoteState: RemoteState;
  localRoutes: RouteHandler;
}

// 聚合代理：/api/agents 的统一入口。state 合并本地 + 远端；带设备前缀的 id、显式 deviceId 与可映射到远端机器人的
// 路径转发到对应设备（去前缀），响应里的记录再加回前缀；未命中的请求原样回放给本地路由。
export function createRemoteProxy(options: RemoteProxyOptions): RouteHandler {
  const { devices, remoteState, localRoutes } = options;

  function device(id: string): DeviceView {
    return devices.get(id);
  }

  function pathDevice(path: string): DeviceView | undefined {
    // 先规范化：`/srv/a/../b/x` 这类路径不能绕过更长前缀的匹配落到别的设备上
    const normalized = posix.normalize(path);
    let best: { device: DeviceView; length: number } | undefined;
    for (const snapshot of remoteState.cachedSnapshots()) {
      for (const workspace of snapshot.workspaces) {
        for (const root of [workspace.path, workspace.realPath]) {
          if (root === undefined) continue;
          if (normalized === root || normalized.startsWith(`${root}/`)) {
            if (best === undefined || root.length > best.length) best = { device: snapshot.device, length: root.length };
          }
        }
      }
    }
    return best?.device;
  }

  // 显式 deviceId > id 前缀 > 路径映射；显式与前缀指向不同设备说明调用方把归属搞混了
  function target(explicit: string | undefined, scoped: string | undefined, mapped: DeviceView | undefined): DeviceView | undefined {
    if (explicit !== undefined) {
      if (scoped !== undefined && scoped !== explicit) throw new HttpError(400, "请求里的 id 不属于同一台设备");
      return device(explicit);
    }
    return scoped === undefined ? mapped : device(scoped);
  }

  function rescore(deviceId: string, payload: unknown): unknown {
    if (typeof payload !== "object" || payload === null) return payload;
    const record = payload as { conversation?: Parameters<typeof scopeConversation>[1]; workspace?: Parameters<typeof scopeWorkspace>[1] };
    const result = { ...record };
    if (typeof result.conversation === "object" && result.conversation !== null) result.conversation = scopeConversation(deviceId, result.conversation);
    if (typeof result.workspace === "object" && result.workspace !== null) result.workspace = scopeWorkspace(device(deviceId), result.workspace);
    return result;
  }

  // 远端 runner 重启后令牌已换：本机缓存的旧令牌会吃 401，按重连处理（重新读 host.json）
  function staleToken(target: DeviceView): HttpError {
    devices.wake(target.id);
    return new HttpError(503, "远端 runner 令牌已失效，正在重连…");
  }

  // 通道失败不能当 500 漏给界面：连接级失败唤醒重连并报 503，超时报 502
  async function call<T>(target: DeviceView, run: (channel: DeviceChannel) => Promise<T>): Promise<T> {
    try {
      return await run(devices.channel(target.id));
    } catch (error) {
      if (error instanceof ChannelError && error.connection) {
        devices.wake(target.id);
        throw new HttpError(503, "设备连接中断，正在重连…");
      }
      if (error instanceof ChannelError) throw new HttpError(502, `远端请求失败：${error.message}`);
      throw error;
    }
  }

  async function forwardJson(target: DeviceView, method: string, path: string, body?: string): Promise<{ status: number; payload: unknown }> {
    const response = await call(target, (channel) => channel.request(method, path, body, FORWARD_TIMEOUT_MS));
    if (response.status === 401) throw staleToken(target);
    let payload: unknown;
    try {
      payload = JSON.parse(response.text);
    } catch {
      payload = { ok: false, error: "远端响应不是合法 JSON" };
    }
    return { status: response.status, payload: rescore(target.id, payload) };
  }

  async function proxySse(target: DeviceView, params: URLSearchParams, request: IncomingMessage, response: ServerResponse): Promise<void> {
    const upstream = await call(target, (channel) => channel.stream(`/api/agents/events?${params.toString()}`));
    if (upstream.status !== 200) {
      if (upstream.status === 401) throw staleToken(target);
      response.writeHead(upstream.status);
      upstream.stream.pipe(response);
      return;
    }
    response.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-cache" });
    upstream.stream.setEncoding("utf8");
    let buffer = "";
    upstream.stream.on("data", (chunk: string) => {
      buffer += chunk;
      for (;;) {
        const index = buffer.indexOf("\n\n");
        if (index === -1) break;
        const block = buffer.slice(0, index);
        buffer = buffer.slice(index + 2);
        if (!block.startsWith("data: ")) {
          response.write(`${block}\n\n`);
          continue;
        }
        try {
          const frame = JSON.parse(block.slice(6)) as { kind?: string };
          // 快照 / 状态帧里的对话记录加回设备前缀，其余帧（delta / 条目事件）原样透传
          response.write(`data: ${JSON.stringify(rescore(target.id, frame))}\n\n`);
        } catch {
          response.write(`${block}\n\n`);
        }
      }
    });
    upstream.stream.on("end", () => response.end());
    upstream.stream.on("error", () => response.end());
    request.on("close", () => upstream.stream.destroy());
  }

  async function proxyBinary(target: DeviceView, pathname: string, params: URLSearchParams, request: IncomingMessage, response: ServerResponse): Promise<void> {
    const upstream = await call(target, (channel) => channel.stream(`${pathname}?${params.toString()}`));
    if (upstream.status === 401) throw staleToken(target);
    const headers: Record<string, string> = {};
    for (const key of ["content-type", "x-content-type-options", "cache-control", "content-security-policy"]) {
      const value = upstream.headers[key];
      if (typeof value === "string") headers[key] = value;
    }
    response.writeHead(upstream.status, headers);
    upstream.stream.on("error", () => response.destroy());
    upstream.stream.pipe(response);
    request.on("close", () => upstream.stream.destroy());
  }

  return {
    keys: localRoutes.keys,
    async handle(request, response, pathname, query) {
      const method = request.method ?? "GET";
      if (pathname === "/api/agents/state" && method === "GET") {
        sendJson(response, 200, await remoteState.state());
        return;
      }
      if (method === "GET") {
        const { deviceId: scoped, params } = unscopeQuery(method, pathname, query);
        // 路径映射只用于图片预览：附件按对话归属走，别的 GET 没有路径可映射
        const mapped = pathname === "/api/agents/fs/file" && query.get("localOnly") !== "1" ? pathDevice(query.get("path") ?? "") : undefined;
        const resolved = target(query.get("deviceId") ?? undefined, scoped, mapped);
        if (pathname === "/api/agents/events") {
          if (resolved !== undefined) return proxySse(resolved, params, request, response);
        } else if (pathname === "/api/agents/attachment" || pathname === "/api/agents/fs/file") {
          if (resolved !== undefined) return proxyBinary(resolved, pathname, params, request, response);
        } else if (pathname === "/api/agents/conversation" || pathname === "/api/agents/workspace/memory" || pathname === "/api/agents/install/status") {
          if (resolved !== undefined) {
            if (READONLY_DIRECTORY.has(pathname)) throw new HttpError(400, "远程 Agent 目录只读");
            const result = await forwardJson(resolved, "GET", `${pathname}?${params.toString()}`);
            sendJson(response, result.status, result.payload as Record<string, unknown>);
            return;
          }
        }
        return localRoutes.handle(request, response, pathname, query);
      }
      if (method !== "POST") return localRoutes.handle(request, response, pathname, query);

      const raw = await readBodyText(request, pathname === "/api/agents/attachment/upload" ? ATTACHMENT_LIMITS.uploadBodyBytes : BODY_LIMIT_BYTES);
      const body = parseJsonObject(raw);
      // localOnly：调用方声明这是本机路径，跳过 id 前缀与路径映射（远端与本机同路径时路径映射无法区分）
      const localOnly = body.localOnly === true;
      const unscoped = unscopeBody(method, pathname, body);
      const mappable = !localOnly && typeof body.path === "string" && (pathname.startsWith("/api/agents/fs/") || pathname.startsWith("/api/agents/git/"));
      const resolved = target(typeof body.deviceId === "string" ? body.deviceId : undefined, unscoped.deviceId, mappable ? pathDevice(body.path as string) : undefined);
      if (resolved === undefined) return localRoutes.handle(replayRequest(raw, request), response, pathname, query);
      if (READONLY_DIRECTORY.has(pathname)) throw new HttpError(400, "远程 Agent 目录只读");
      const result = await forwardJson(resolved, "POST", pathname, unscoped.changed ? JSON.stringify(unscoped.body) : raw);
      sendJson(response, result.status, result.payload as Record<string, unknown>);
    },
  };
}
