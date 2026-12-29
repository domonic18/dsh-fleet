import type { IncomingMessage, ServerResponse } from "node:http";
import type { McpProbeResult, SettingsDescribeValue, SettingsNamespaceView, SettingsPathOp } from "../dsh-client/types.js";
import { readJsonBody, requireBool, requireString } from "./body.js";
import type { DshBridge } from "./dsh-bridge.js";
import { rpc } from "./dsh-rpc.js";
import { HttpError, sendJson } from "./errors.js";
import type { RouteHandler } from "./route.js";
import { openSse } from "./sse.js";

const MCP_NS = "mcp-manager";
// 宿主 mcp-manager 的 server key：同时也是工具名前缀，限制同宿主
const MCP_NAME = /^[A-Za-z0-9_-]{1,32}$/;

interface Call {
  request: IncomingMessage;
  response: ServerResponse;
}

type Handler = (call: Call) => Promise<void>;

interface McpServerState {
  name: string;
  entry: Record<string, unknown>;
  own: boolean;
}

interface McpState {
  ok: true;
  writable: boolean;
  revision: number;
  servers: McpServerState[];
}

function plainObject(raw: unknown): Record<string, unknown> | undefined {
  return raw !== null && typeof raw === "object" && !Array.isArray(raw) ? (raw as Record<string, unknown>) : undefined;
}

function serverMap(container: unknown): Record<string, unknown> {
  const servers = plainObject(container)?.servers;
  return plainObject(servers) ?? {};
}

function toState(ns: SettingsNamespaceView, writable: boolean): McpState {
  const resolved = serverMap(ns.value);
  const user = serverMap(ns.user);
  return {
    ok: true,
    writable,
    revision: ns.revision,
    servers: Object.keys(resolved).map((name) => ({
      name,
      entry: plainObject(resolved[name]) ?? {},
      own: Object.prototype.hasOwnProperty.call(user, name),
    })),
  };
}

function findNamespace(desc: SettingsDescribeValue): SettingsNamespaceView {
  const ns = desc.namespaces.find((item) => item.ns === MCP_NS);
  if (ns === undefined) throw new HttpError(502, "引擎未提供 mcp-manager 配置");
  return ns;
}

function stringRecord(raw: unknown, field: string): Record<string, string> {
  if (raw === undefined) return {};
  const record = plainObject(raw);
  if (record === undefined) throw new HttpError(400, `参数须为字符串映射：${field}`);
  const out: Record<string, string> = {};
  for (const [key, value] of Object.entries(record)) {
    if (typeof value !== "string") throw new HttpError(400, `参数须为字符串映射：${field}`);
    out[key] = value;
  }
  return out;
}

function optionalNumber(entry: Record<string, unknown>, key: string): number | undefined {
  const value = entry[key];
  if (value === undefined) return undefined;
  if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) throw new HttpError(400, `参数须为正数：${key}`);
  return value;
}

function parseCommon(entry: Record<string, unknown>, out: Record<string, unknown>): void {
  const enabled = entry.enabled;
  if (enabled !== undefined && typeof enabled !== "boolean") throw new HttpError(400, "参数须为布尔：enabled");
  const toolLoading = entry.toolLoading;
  if (toolLoading !== undefined && toolLoading !== "eager" && toolLoading !== "on-demand") {
    throw new HttpError(400, "工具加载方式须为 eager 或 on-demand");
  }
  out.enabled = enabled ?? true;
  if (toolLoading !== undefined) out.toolLoading = toolLoading;
  for (const key of ["toolCallTimeoutMs", "startupTimeoutMs", "closeTimeoutMs"] as const) {
    const value = optionalNumber(entry, key);
    if (value !== undefined) out[key] = value;
  }
  const reconnect = plainObject(entry.reconnect);
  if (reconnect !== undefined) out.reconnect = reconnect;
}

// 表单载荷 → 宿主条目：按传输方式只保留本组键（换传输即丢另一组），未改动的 oauth/reconnect/超时原样带回
function parseEntry(raw: unknown, name: string): Record<string, unknown> {
  const entry = plainObject(raw);
  if (entry === undefined) throw new HttpError(400, "缺少参数：entry");
  const transport = entry.transport;
  if (transport !== "stdio" && transport !== "streamable-http") {
    throw new HttpError(400, "传输方式须为 stdio 或 streamable-http");
  }
  const out: Record<string, unknown> = { transport };
  parseCommon(entry, out);
  if (transport === "stdio") {
    const command = entry.command;
    if (typeof command !== "string" || command.trim().length === 0) throw new HttpError(400, "stdio 服务器须填写启动命令");
    const args = entry.args;
    if (args !== undefined && (!Array.isArray(args) || args.some((item) => typeof item !== "string"))) {
      throw new HttpError(400, "参数须为字符串数组：args");
    }
    out.command = command.trim();
    out.args = args ?? [];
    out.env = stringRecord(entry.env, "env");
    out.cwd = typeof entry.cwd === "string" ? entry.cwd.trim() : "";
    return out;
  }
  const url = entry.url;
  if (typeof url !== "string" || url.trim().length === 0) throw new HttpError(400, "HTTP 服务器须填写 URL");
  const trimmed = url.trim();
  // 含 ${ 模板（凭据/变量替换）的 URL 交给宿主校验
  if (!trimmed.includes("${") && !/^https?:\/\/\S+$/i.test(trimmed)) {
    throw new HttpError(400, "URL 须为 http:// 或 https:// 地址");
  }
  out.url = trimmed;
  out.headers = stringRecord(entry.headers, "headers");
  const oauth = plainObject(entry.oauth);
  if (oauth !== undefined) {
    out.oauth = typeof oauth.credentialKey === "string" && oauth.credentialKey.length > 0 ? oauth : { ...oauth, credentialKey: `mcp-client/${name}` };
  }
  return out;
}

function requireRevision(body: Record<string, unknown>): number {
  const value = body.expectedRevision;
  if (typeof value !== "number" || !Number.isInteger(value) || value < 0) {
    throw new HttpError(400, "缺少参数：expectedRevision");
  }
  return value;
}

// 每条 SSE 独占一条 watch 连接：watch 每帧都是全量视图，统一按 snapshot 帧下发（客户端据此归零重连退避）
async function handleMcpEvents(response: ServerResponse, bridge: DshBridge): Promise<void> {
  const followClient = await bridge.followClient();
  const sse = openSse(response);
  const iterator = followClient.watchMcpServers()[Symbol.asyncIterator]();
  sse.onClose(() => followClient.close());
  void (async () => {
    try {
      for (;;) {
        const { done, value } = await iterator.next();
        if (done === true) break;
        sse.send({ kind: "snapshot", servers: value });
      }
      sse.close();
    } catch (error) {
      sse.send({ kind: "notice", text: `引擎流中断：${error instanceof Error ? error.message : String(error)}` });
      sse.close();
    } finally {
      followClient.close();
    }
  })();
}

export function createDshMcpRoutes(bridge: DshBridge): RouteHandler {
  const loadState = (): Promise<McpState> =>
    rpc(bridge, (client) => client.settingsDescribe()).then((desc) => toState(findNamespace(desc), desc.writable));

  const mutate = async (ops: SettingsPathOp[], expectedRevision: number): Promise<McpState> => {
    const view = await rpc(bridge, (client) => client.settingsMutate(MCP_NS, ops, expectedRevision));
    return toState(view, true);
  };

  const routes = new Map<string, Handler>([
    [
      "GET /api/dsh/mcp",
      async ({ response }) => {
        sendJson(response, 200, await loadState());
      },
    ],
    [
      "POST /api/dsh/mcp/save",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const name = requireString(body, "name").trim();
        if (!MCP_NAME.test(name)) throw new HttpError(400, "服务器名称须为 1–32 位字母、数字、下划线或连字符");
        const entry = parseEntry(body.entry, name);
        const state = await mutate([{ op: "set", path: ["servers", name], value: entry }], requireRevision(body));
        sendJson(response, 200, state);
      },
    ],
    [
      "POST /api/dsh/mcp/delete",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const name = requireString(body, "name");
        const expectedRevision = requireRevision(body);
        const current = await loadState();
        const target = current.servers.find((server) => server.name === name);
        if (target === undefined) throw new HttpError(404, "MCP 服务器不存在");
        if (!target.own) throw new HttpError(400, "内置服务器不可删除");
        sendJson(response, 200, await mutate([{ op: "unset", path: ["servers", name] }], expectedRevision));
      },
    ],
    [
      "POST /api/dsh/mcp/enabled",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const name = requireString(body, "name");
        const enabled = requireBool(body, "enabled");
        const expectedRevision = requireRevision(body);
        const current = await loadState();
        if (!current.servers.some((server) => server.name === name)) throw new HttpError(404, "MCP 服务器不存在");
        sendJson(response, 200, await mutate([{ op: "set", path: ["servers", name, "enabled"], value: enabled }], expectedRevision));
      },
    ],
    [
      "POST /api/dsh/mcp/probe",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const name = requireString(body, "name");
        const probe: McpProbeResult = await rpc(bridge, (client) => client.probeMcpServer(name));
        sendJson(response, 200, { ok: true, probe });
      },
    ],
    [
      "POST /api/dsh/mcp/restart",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        await rpc(bridge, (client) => client.restartMcpServer(requireString(body, "name")));
        sendJson(response, 200, { ok: true });
      },
    ],
    [
      "GET /api/dsh/mcp/events",
      async ({ response }) => {
        await handleMcpEvents(response, bridge);
      },
    ],
  ]);

  return {
    async handle(request, response, pathname) {
      const handler = routes.get(`${request.method ?? "GET"} ${pathname}`);
      if (handler === undefined) throw new HttpError(404, "not found");
      await handler({ request, response });
    },
  };
}
