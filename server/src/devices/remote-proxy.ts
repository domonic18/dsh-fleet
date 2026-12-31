import { PassThrough } from "node:stream";
import type { IncomingMessage, ServerResponse } from "node:http";
import { HttpError, sendJson } from "../http/errors.js";
import type { RouteHandler } from "../http/route.js";
import type { DeviceManager } from "./manager.js";
import type { RemoteState } from "./remote-state.js";
import { scopeConversation, scopeWorkspace } from "./remote-state.js";
import { unscopeId } from "./scoped-id.js";
import type { DeviceView } from "./types.js";

const ID_FIELDS = ["conversationId", "workspaceId", "id", "agentId"] as const;
const READONLY_DIRECTORY = new Set(["/api/agents/directory/save", "/api/agents/directory/remove", "/api/agents/install/start", "/api/agents/install/status"]);

// 与 http/body.readJsonBody 同语义，但保留原文供转发或回放给本地路由
async function readBodyText(request: IncomingMessage, limitBytes: number): Promise<string> {
  const contentType = String(request.headers["content-type"] ?? "");
  if (!contentType.toLowerCase().startsWith("application/json")) throw new HttpError(415, "请求须为 application/json");
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = chunk as Buffer;
    size += buffer.length;
    if (size > limitBytes) throw new HttpError(413, "请求体过大");
    chunks.push(buffer);
  }
  return Buffer.concat(chunks).toString("utf8");
}

function replayRequest(raw: string, original: IncomingMessage): IncomingMessage {
  const stream = new PassThrough();
  stream.end(raw);
  // 本地路由按「方法 + 路径」查表：回放必须带上 method 与 url，不只是 body 与 headers
  Object.assign(stream, { headers: original.headers, method: original.method, url: original.url });
  return stream as unknown as IncomingMessage;
}

function parseBody(raw: string): Record<string, unknown> {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new HttpError(400, "请求体不是合法 JSON");
  }
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) throw new HttpError(400, "请求体须为 JSON 对象");
  return parsed as Record<string, unknown>;
}

export interface RemoteProxyOptions {
  devices: DeviceManager;
  remoteState: RemoteState;
  localRoutes: RouteHandler;
}

// 聚合代理：/api/agents 的统一入口。state 合并本地 + 远端；带设备前缀的 id 与可映射到远端机器人的
// 路径转发到对应设备（去前缀），响应里的记录再加回前缀；未命中的请求原样回放给本地路由。
export function createRemoteProxy(options: RemoteProxyOptions): RouteHandler {
  const { devices, remoteState, localRoutes } = options;

  function device(id: string): DeviceView {
    return devices.get(id);
  }

  function pathDevice(path: string): DeviceView | undefined {
    let best: { device: DeviceView; length: number } | undefined;
    for (const snapshot of remoteState.cachedSnapshots()) {
      for (const workspace of snapshot.workspaces) {
        for (const root of [workspace.path, workspace.realPath]) {
          if (root === undefined) continue;
          if (path === root || path.startsWith(`${root}/`)) {
            if (best === undefined || root.length > best.length) best = { device: snapshot.device, length: root.length };
          }
        }
      }
    }
    return best?.device;
  }

  function rescore(deviceId: string, payload: unknown): unknown {
    if (typeof payload !== "object" || payload === null) return payload;
    const record = payload as { conversation?: Parameters<typeof scopeConversation>[1]; workspace?: Parameters<typeof scopeWorkspace>[1] };
    const result = { ...record };
    if (result.conversation !== undefined) result.conversation = scopeConversation(deviceId, result.conversation);
    if (result.workspace !== undefined) result.workspace = scopeWorkspace(device(deviceId), result.workspace);
    return result;
  }

  function unscopeBody(body: Record<string, unknown>): Record<string, unknown> {
    const result = { ...body };
    delete result.deviceId;
    delete result.localOnly;
    for (const key of ID_FIELDS) {
      const value = result[key];
      if (typeof value === "string") result[key] = unscopeId(value).localId;
    }
    return result;
  }

  async function forwardJson(target: DeviceView, method: string, path: string, body?: unknown): Promise<{ status: number; payload: unknown }> {
    const channel = devices.channel(target.id);
    const response = await channel.request(method, path, body);
    let payload: unknown;
    try {
      payload = JSON.parse(response.text);
    } catch {
      payload = { ok: false, error: "远端响应不是合法 JSON" };
    }
    return { status: response.status, payload: rescore(target.id, payload) };
  }

  function unscopedQuery(query: URLSearchParams): string {
    const params = new URLSearchParams(query);
    params.delete("deviceId");
    params.delete("localOnly");
    for (const key of ID_FIELDS) {
      const value = params.get(key);
      if (value !== null) params.set(key, unscopeId(value).localId);
    }
    return params.toString();
  }

  async function proxySse(target: DeviceView, query: URLSearchParams, request: IncomingMessage, response: ServerResponse): Promise<void> {
    const channel = devices.channel(target.id);
    const upstream = await channel.stream(`/api/agents/events?${unscopedQuery(query)}`);
    if (upstream.status !== 200) {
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

  async function proxyBinary(target: DeviceView, pathname: string, query: URLSearchParams, request: IncomingMessage, response: ServerResponse): Promise<void> {
    const channel = devices.channel(target.id);
    const upstream = await channel.stream(`${pathname}?${unscopedQuery(query)}`);
    const headers: Record<string, string> = {};
    for (const key of ["content-type", "x-content-type-options", "cache-control", "content-security-policy"]) {
      const value = upstream.headers[key];
      if (typeof value === "string") headers[key] = value;
    }
    response.writeHead(upstream.status, headers);
    upstream.stream.pipe(response);
    request.on("close", () => upstream.stream.destroy());
  }

  return {
    async handle(request, response, pathname, query) {
      const method = request.method ?? "GET";
      if (pathname === "/api/agents/state" && method === "GET") {
        sendJson(response, 200, await remoteState.state());
        return;
      }
      if (method === "GET") {
        if (pathname === "/api/agents/events") {
          const { deviceId } = unscopeId(query.get("conversationId") ?? "");
          if (deviceId !== undefined) return proxySse(device(deviceId), query, request, response);
        } else if (pathname === "/api/agents/attachment" || pathname === "/api/agents/fs/file") {
          // 显式 deviceId / localOnly=1 优先于路径映射（远端与本机同路径时路径映射无法区分）
          const explicitDevice = query.get("deviceId");
          const scoped = unscopeId(query.get("conversationId") ?? "");
          const target = explicitDevice !== null
            ? device(explicitDevice)
            : scoped.deviceId !== undefined
              ? device(scoped.deviceId)
              : pathname === "/api/agents/fs/file" && query.get("localOnly") !== "1"
                ? pathDevice(query.get("path") ?? "")
                : undefined;
          if (target !== undefined) return proxyBinary(target, pathname, query, request, response);
        } else if (pathname === "/api/agents/conversation" || pathname === "/api/agents/workspace/memory" || pathname === "/api/agents/install/status") {
          const scopedField = pathname === "/api/agents/workspace/memory" ? "id" : pathname === "/api/agents/install/status" ? "agentId" : "conversationId";
          const { deviceId } = unscopeId(query.get(scopedField) ?? "");
          if (deviceId !== undefined) {
            if (READONLY_DIRECTORY.has(pathname)) throw new HttpError(400, "远程 Agent 目录只读");
            const result = await forwardJson(device(deviceId), "GET", `${pathname}?${unscopedQuery(query)}`);
            sendJson(response, result.status, result.payload as Record<string, unknown>);
            return;
          }
        }
        return localRoutes.handle(request, response, pathname, query);
      }
      if (method !== "POST") return localRoutes.handle(request, response, pathname, query);

      const raw = await readBodyText(request, pathname === "/api/agents/attachment/upload" ? 28_000_000 : 1_000_000);
      const body = parseBody(raw);
      let target: DeviceView | undefined;
      const explicitDevice = typeof body.deviceId === "string" ? body.deviceId : undefined;
      // localOnly：调用方声明这是本机路径，跳过 id 前缀与路径映射（远端与本机同路径时路径映射无法区分）
      const localOnly = body.localOnly === true;
      if (explicitDevice !== undefined) {
        target = device(explicitDevice);
      } else if (!localOnly) {
        for (const key of ID_FIELDS) {
          const value = body[key];
          if (typeof value !== "string") continue;
          const { deviceId } = unscopeId(value);
          if (deviceId !== undefined) {
            target = device(deviceId);
            break;
          }
        }
        if (target === undefined && typeof body.path === "string" && (pathname.startsWith("/api/agents/fs/") || pathname.startsWith("/api/agents/git/"))) {
          target = pathDevice(body.path);
        }
      }
      if (target === undefined) return localRoutes.handle(replayRequest(raw, request), response, pathname, query);
      if (READONLY_DIRECTORY.has(pathname)) throw new HttpError(400, "远程 Agent 目录只读");
      const result = await forwardJson(target, "POST", pathname, unscopeBody(body));
      sendJson(response, result.status, result.payload as Record<string, unknown>);
    },
  };
}
