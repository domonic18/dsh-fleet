import type { IncomingMessage, ServerResponse } from "node:http";
import type { DshClient, ModelSelection } from "../dsh-client/client.js";
import { optionalString, readJsonBody, requireBool, requireString } from "./body.js";
import type { DshBridge } from "./dsh-bridge.js";
import { handleDshEvents } from "./dsh-events.js";
import { createDshMcpRoutes } from "./dsh-mcp-routes.js";
import { manage, rpc as rpcOn } from "./dsh-rpc.js";
import { HttpError, sendJson } from "./errors.js";
import type { RouteHandler } from "./route.js";

const MAX_PROMPT = 20_000;
// 宿主标题上限（超出会被静默截断），前置校验给明确错误
const MAX_SESSION_TITLE = 80;

interface Call {
  request: IncomingMessage;
  response: ServerResponse;
  query: URLSearchParams;
}

type Handler = (call: Call) => Promise<void>;

export function createDshRoutes(bridge: DshBridge): RouteHandler {
  const rpc = <T>(run: (client: DshClient) => Promise<T>): Promise<T> => rpcOn(bridge, run);
  const mcpRoutes = createDshMcpRoutes(bridge);

  const routes = new Map<string, Handler>([
    [
      "GET /api/dsh/state",
      async ({ response }) => {
        sendJson(response, 200, { ok: true, ...(await bridge.state()) });
      },
    ],
    [
      "GET /api/dsh/models",
      async ({ response }) => {
        sendJson(response, 200, { ok: true, catalog: await rpc((client) => client.modelsCatalog()) });
      },
    ],
    [
      "GET /api/dsh/sessions",
      async ({ response }) => {
        const result = await bridge.sessions();
        sendJson(response, 200, { ok: true, sessions: result.sessions, source: result.source });
      },
    ],
    [
      "POST /api/dsh/session/create",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const cwd = optionalString(body, "cwd");
        const ref = await rpc((client) => client.createSession(cwd === undefined || cwd.length === 0 ? {} : { cwd }));
        bridge.registerSession(ref);
        sendJson(response, 200, { ok: true, session: ref });
      },
    ],
    [
      "POST /api/dsh/session/rename",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const title = requireString(body, "title").trim();
        if (title.length === 0) throw new HttpError(400, "标题不能为空");
        if (title.length > MAX_SESSION_TITLE) throw new HttpError(400, `标题过长（上限 ${String(MAX_SESSION_TITLE)} 字符）`);
        const renamed = await manage(() => bridge.renameSession(requireString(body, "sessionId"), title));
        sendJson(response, 200, { ok: true, title: renamed });
      },
    ],
    [
      "POST /api/dsh/session/archive",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        await manage(() => bridge.archiveSession(requireString(body, "sessionId")));
        sendJson(response, 200, { ok: true });
      },
    ],
    [
      "POST /api/dsh/session/unarchive",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        await manage(() => bridge.unarchiveSession(requireString(body, "sessionId")));
        sendJson(response, 200, { ok: true });
      },
    ],
    [
      "POST /api/dsh/session/pin",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        await manage(() => bridge.pinSession(requireString(body, "sessionId"), requireBool(body, "pinned")));
        sendJson(response, 200, { ok: true });
      },
    ],
    [
      "POST /api/dsh/selectModel",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const selection: ModelSelection = { provider: requireString(body, "provider"), model: requireString(body, "model") };
        const reasoningEffort = optionalString(body, "reasoningEffort");
        if (reasoningEffort !== undefined && reasoningEffort.length > 0) selection.reasoningEffort = reasoningEffort;
        const selected = await rpc((client) => client.selectModel(requireString(body, "sessionId"), selection));
        sendJson(response, 200, { ok: true, selection: selected });
      },
    ],
    [
      "POST /api/dsh/prompt",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const text = requireString(body, "text").trim();
        if (text.length === 0) throw new HttpError(400, "消息不能为空");
        if (text.length > MAX_PROMPT) throw new HttpError(400, `消息过长（上限 ${String(MAX_PROMPT)} 字符）`);
        await rpc((client) => client.prompt(requireString(body, "sessionId"), text));
        sendJson(response, 200, { ok: true });
      },
    ],
    [
      "GET /api/dsh/permissions",
      async ({ response }) => {
        sendJson(response, 200, { ok: true, catalog: await rpc((client) => client.permissionCatalog()) });
      },
    ],
    [
      "POST /api/dsh/permission",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const preset = requireString(body, "preset").trim();
        if (preset.length === 0) throw new HttpError(400, "权限模式不能为空");
        const currentValue = await rpc((client) => client.setPermission(requireString(body, "sessionId"), preset));
        sendJson(response, 200, { ok: true, currentValue });
      },
    ],
    [
      "POST /api/dsh/queue/remove",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        await rpc((client) => client.removeQueued(requireString(body, "sessionId"), requireString(body, "itemId")));
        sendJson(response, 200, { ok: true });
      },
    ],
    [
      "POST /api/dsh/cancel",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        await rpc((client) => client.cancel(requireString(body, "sessionId")));
        sendJson(response, 200, { ok: true });
      },
    ],
    [
      "GET /api/dsh/skills",
      async ({ response, query }) => {
        const sessionId = query.get("sessionId") ?? "";
        if (sessionId.length === 0) throw new HttpError(400, "缺少参数：sessionId");
        const skills = await rpc((client) => client.listSkills(sessionId));
        sendJson(response, 200, { ok: true, skills });
      },
    ],
    [
      "GET /api/dsh/events",
      async ({ response, query }) => {
        await handleDshEvents(response, bridge, query.get("sessionId") ?? "");
      },
    ],
  ]);
  return {
    async handle(request, response, pathname, query) {
      if (pathname.startsWith("/api/dsh/mcp/") || pathname === "/api/dsh/mcp") {
        await mcpRoutes.handle(request, response, pathname, query);
        return;
      }
      const handler = routes.get(`${request.method ?? "GET"} ${pathname}`);
      if (handler === undefined) {
        throw new HttpError(404, "not found");
      }
      await handler({ request, response, query });
    },
  };
}
