import type { IncomingMessage, ServerResponse } from "node:http";
import type { DshClient, ModelSelection } from "../dsh-client/client.js";
import { DshRpcError } from "../dsh-client/envelope.js";
import { optionalString, readJsonBody, requireString } from "./body.js";
import type { DshBridge } from "./dsh-bridge.js";
import { handleDshEvents } from "./dsh-events.js";
import { HttpError, sendJson } from "./errors.js";
import type { RouteHandler } from "./route.js";

const MAX_PROMPT = 20_000;

interface Call {
  request: IncomingMessage;
  response: ServerResponse;
  query: URLSearchParams;
}

type Handler = (call: Call) => Promise<void>;

export function createDshRoutes(bridge: DshBridge): RouteHandler {
  async function rpc<T>(run: (client: DshClient) => Promise<T>): Promise<T> {
    try {
      return await run(await bridge.client());
    } catch (error) {
      if (error instanceof HttpError) throw error;
      if (error instanceof DshRpcError) throw new HttpError(502, error.message, { cause: error });
      throw error;
    }
  }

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
      "POST /api/dsh/cancel",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        await rpc((client) => client.cancel(requireString(body, "sessionId")));
        sendJson(response, 200, { ok: true });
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
      const handler = routes.get(`${request.method ?? "GET"} ${pathname}`);
      if (handler === undefined) {
        throw new HttpError(404, "not found");
      }
      await handler({ request, response, query });
    },
  };
}
