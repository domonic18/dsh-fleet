import type { IncomingMessage, ServerResponse } from "node:http";
import { homeDirectory } from "../agents/fs-list.js";
import type { AgentsService } from "../agents/service.js";
import { normalizeWorkspacePath } from "../agents/store-records.js";
import { optionalString, readJsonBody } from "./body.js";
import { HttpError, sendJson } from "./errors.js";
import type { RouteHandler } from "./route.js";

interface Call {
  request: IncomingMessage;
  response: ServerResponse;
  query: URLSearchParams;
}

type Handler = (call: Call) => Promise<void>;

// /api/agents/fs/* 与 /api/agents/git/*：工作区文件树与 git 状态，由 agents-routes 按前缀转交
export function createAgentsFsRoutes(service: AgentsService): RouteHandler {
  const routes = new Map<string, Handler>([
    [
      "POST /api/agents/fs/list",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const listing = service.listDirectories(optionalString(body, "path") ?? homeDirectory());
        if (!listing.ok) {
          throw new HttpError(400, listing.error);
        }
        sendJson(response, 200, listing);
      },
    ],
    [
      "POST /api/agents/fs/tree",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const listing = service.fileTree(optionalString(body, "path") ?? homeDirectory());
        if (!listing.ok) {
          throw new HttpError(400, listing.error);
        }
        sendJson(response, 200, listing);
      },
    ],
    [
      "POST /api/agents/git/status",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const path = normalizeWorkspacePath(optionalString(body, "path") ?? homeDirectory());
        if (path === undefined) throw new HttpError(400, "路径须为绝对路径");
        sendJson(response, 200, { ok: true, status: await service.gitStatus(path) });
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
