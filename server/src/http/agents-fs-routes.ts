import type { IncomingMessage, ServerResponse } from "node:http";
import { homeDirectory } from "../agents/fs-list.js";
import type { AgentsService } from "../agents/service.js";
import { normalizeWorkspacePath } from "../agents/store-records.js";
import { WorkspaceFileError } from "../agents/workspace-files.js";
import { optionalString, readJsonBody } from "./body.js";
import { HttpError, sendBinary, sendJson } from "./errors.js";
import type { RouteHandler } from "./route.js";

interface Call {
  request: IncomingMessage;
  response: ServerResponse;
  query: URLSearchParams;
}

type Handler = (call: Call) => Promise<void>;

function toHttpError(error: unknown): unknown {
  if (error instanceof WorkspaceFileError) return new HttpError(error.status, error.message);
  return error;
}

// 工作区图片走 <img> 加载，可能被直接当页面打开：禁止一切脚本与子资源加载
const FILE_HEADERS = { "content-security-policy": "default-src 'none'; style-src 'unsafe-inline'; sandbox" };

// /api/agents/fs/* 与 /api/agents/git/*：工作区文件树、文件读写与 git 状态，由 agents-routes 按前缀转交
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
    [
      "POST /api/agents/fs/read",
      async ({ request, response }) => {
        const path = String((await readJsonBody(request))["path"] ?? "");
        try {
          sendJson(response, 200, { ok: true, file: service.files.read(path) });
        } catch (error) {
          throw toHttpError(error);
        }
      },
    ],
    [
      "GET /api/agents/fs/file",
      async ({ response, query }) => {
        const path = query.get("path") ?? "";
        if (path.length === 0) throw new HttpError(400, "缺少参数：path");
        try {
          const image = service.files.image(path);
          sendBinary(response, image.bytes, image.mimeType, FILE_HEADERS);
        } catch (error) {
          throw toHttpError(error);
        }
      },
    ],
    [
      "POST /api/agents/fs/create",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const kind = body["kind"];
        if (kind !== "file" && kind !== "dir") throw new HttpError(400, "kind 须为 file 或 dir");
        const path = String(body["path"] ?? "");
        try {
          sendJson(response, 200, { ok: true, path: service.files.create(path, kind) });
        } catch (error) {
          throw toHttpError(error);
        }
      },
    ],
    [
      "POST /api/agents/fs/rename",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        try {
          sendJson(response, 200, { ok: true, path: service.files.rename(String(body["path"] ?? ""), String(body["name"] ?? "")) });
        } catch (error) {
          throw toHttpError(error);
        }
      },
    ],
    [
      "POST /api/agents/fs/delete",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        try {
          const ticket = service.files.remove(String(body["path"] ?? ""));
          sendJson(response, 200, { ok: true, token: ticket.token, path: ticket.path });
        } catch (error) {
          throw toHttpError(error);
        }
      },
    ],
    [
      "POST /api/agents/fs/restore",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        try {
          sendJson(response, 200, { ok: true, path: service.files.restore(String(body["token"] ?? "")) });
        } catch (error) {
          throw toHttpError(error);
        }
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
