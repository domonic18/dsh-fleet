import type { IncomingMessage, ServerResponse } from "node:http";
import { homeDirectory, listDirectories } from "../agents/fs-list.js";
import type { AgentsService } from "../agents/service.js";
import type { ConfigureConversationInput, CreateConversationInput, WorkspaceUpdateInput } from "../agents/types.js";
import { handleAgentsEvents } from "./agents-events.js";
import { optionalBool, optionalString, readJsonBody, requireBool, requireString } from "./body.js";
import { HttpError, sendJson, sendResult } from "./errors.js";
import type { RouteHandler } from "./route.js";

interface Call {
  request: IncomingMessage;
  response: ServerResponse;
  query: URLSearchParams;
}

type Handler = (call: Call) => Promise<void>;

export function createAgentsRoutes(service: AgentsService): RouteHandler {
  const { manager } = service;
  const routes = new Map<string, Handler>([
    [
      "GET /api/agents/state",
      async ({ response }) => {
        sendJson(response, 200, {
          workspaces: manager.listWorkspaces(),
          conversations: manager.listConversations(),
          catalog: service.catalog(),
          home: homeDirectory(),
        });
      },
    ],
    [
      "POST /api/agents/models",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const models = await service.models(requireString(body, "agentId"));
        if (models === undefined) {
          throw new HttpError(404, "Agent 不存在");
        }
        sendJson(response, 200, { ok: true, models });
      },
    ],
    [
      "POST /api/agents/fs/list",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const listing = listDirectories(optionalString(body, "path") ?? homeDirectory());
        if (!listing.ok) {
          throw new HttpError(400, listing.error);
        }
        sendJson(response, 200, listing);
      },
    ],
    [
      "POST /api/agents/workspace/add",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.addWorkspace(requireString(body, "path")));
      },
    ],
    [
      "POST /api/agents/workspace/remove",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.removeWorkspace(requireString(body, "id")));
      },
    ],
    [
      "POST /api/agents/workspace/update",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const input: WorkspaceUpdateInput = {};
        const name = optionalString(body, "name");
        if (name !== undefined) {
          input.name = name;
        }
        const pinned = optionalBool(body, "pinned");
        if (pinned !== undefined) {
          input.pinned = pinned;
        }
        const group = optionalString(body, "group");
        if (group !== undefined) {
          input.group = group;
        }
        sendResult(response, await manager.updateWorkspace(requireString(body, "id"), input));
      },
    ],
    [
      "POST /api/agents/conversation/create",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const input: CreateConversationInput = {
          workspaceId: requireString(body, "workspaceId"),
          agentId: requireString(body, "agentId"),
        };
        const model = optionalString(body, "model");
        if (model !== undefined) {
          input.model = model;
        }
        const permissionMode = optionalString(body, "permissionMode");
        if (permissionMode !== undefined) {
          input.permissionMode = permissionMode;
        }
        sendResult(response, await manager.createConversation(input));
      },
    ],
    [
      "POST /api/agents/conversation/configure",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const input: ConfigureConversationInput = {};
        const model = optionalString(body, "model");
        if (model !== undefined) {
          input.model = model;
        }
        const permissionMode = optionalString(body, "permissionMode");
        if (permissionMode !== undefined) {
          input.permissionMode = permissionMode;
        }
        sendResult(response, await manager.configureConversation(requireString(body, "conversationId"), input));
      },
    ],
    [
      "POST /api/agents/conversation/rename",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.renameConversation(requireString(body, "conversationId"), requireString(body, "title")));
      },
    ],
    [
      "POST /api/agents/conversation/pin",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.pinConversation(requireString(body, "conversationId"), requireBool(body, "pinned")));
      },
    ],
    [
      "POST /api/agents/conversation/delete",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.deleteConversation(requireString(body, "conversationId")));
      },
    ],
    [
      "POST /api/agents/conversation/prompt",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.prompt(requireString(body, "conversationId"), requireString(body, "text")));
      },
    ],
    [
      "POST /api/agents/conversation/cancel",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, manager.cancel(requireString(body, "conversationId")));
      },
    ],
    [
      "POST /api/agents/conversation/respond",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const rawId = body["requestId"];
        const requestId = typeof rawId === "number" && Number.isFinite(rawId) ? String(rawId) : requireString(body, "requestId");
        const decision = body["decision"];
        if (typeof decision !== "object" || decision === null || Array.isArray(decision)) {
          throw new HttpError(400, "缺少参数：decision");
        }
        sendResult(response, manager.respond(requireString(body, "conversationId"), requestId, decision as Record<string, unknown>));
      },
    ],
    [
      "GET /api/agents/conversation",
      async ({ response, query }) => {
        const conversationId = query.get("conversationId") ?? "";
        if (conversationId.length === 0) {
          throw new HttpError(400, "缺少参数：conversationId");
        }
        const snapshot = manager.snapshot(conversationId);
        if (snapshot === undefined) {
          throw new HttpError(404, "对话不存在");
        }
        sendJson(response, 200, snapshot);
      },
    ],
    [
      "GET /api/agents/events",
      ({ response, query }) => {
        handleAgentsEvents(response, manager, query.get("conversationId") ?? "");
        return Promise.resolve();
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
