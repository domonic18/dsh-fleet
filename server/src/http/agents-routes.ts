import type { IncomingMessage, ServerResponse } from "node:http";
import { ATTACHMENT_LIMITS, AttachmentError } from "../agents/attachments.js";
import { homeDirectory, listDirectories } from "../agents/fs-list.js";
import type { AgentsService } from "../agents/service.js";
import type { AgentDirectoryListing, ConfigureConversationInput, CreateConversationInput, WorkspaceUpdateInput } from "../agents/types.js";
import { WorkspaceMemoryError } from "../agents/workspace-memory.js";
import { handleAgentsEvents } from "./agents-events.js";
import { optionalBool, optionalString, optionalStringArray, readJsonBody, requireBool, requireString } from "./body.js";
import { HttpError, sendBinary, sendJson, sendResult } from "./errors.js";
import type { RouteHandler } from "./route.js";

interface Call {
  request: IncomingMessage;
  response: ServerResponse;
  query: URLSearchParams;
}

type Handler = (call: Call) => Promise<void>;

function toHttpError(error: unknown): unknown {
  if (error instanceof AttachmentError || error instanceof WorkspaceMemoryError) return new HttpError(error.status, error.message);
  return error;
}

export function createAgentsRoutes(service: AgentsService): RouteHandler {
  const { manager } = service;
  const routes = new Map<string, Handler>([
    [
      "GET /api/agents/state",
      async ({ response }) => {
        sendJson(response, 200, {
          workspaces: manager.listWorkspaces(),
          conversations: manager.listConversations(),
          pendingRequests: manager.pendingRequests(),
          catalog: await service.catalog(),
          home: homeDirectory(),
          dataDir: service.dataDir,
        });
      },
    ],
    [
      "GET /api/agents/directory",
      async ({ response }) => {
        sendJson(response, 200, {
          ok: true,
          agents: service.entries(),
          userIds: service.userIds(),
          builtinIds: service.builtinIds(),
        } satisfies AgentDirectoryListing);
      },
    ],
    [
      "POST /api/agents/directory/save",
      async ({ request, response }) => {
        sendResult(response, await service.saveAgent(await readJsonBody(request)));
      },
    ],
    [
      "POST /api/agents/directory/remove",
      async ({ request, response }) => {
        sendResult(response, await service.removeAgent(requireString(await readJsonBody(request), "id")));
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
      "POST /api/agents/install/start",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, service.startInstall(requireString(body, "agentId")));
      },
    ],
    [
      "GET /api/agents/install/status",
      async ({ response, query }) => {
        const agentId = query.get("agentId") ?? "";
        if (agentId.length === 0) throw new HttpError(400, "缺少参数：agentId");
        sendJson(response, 200, service.installStatus(agentId));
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
        const avatarIcon = optionalString(body, "avatarIcon");
        if (avatarIcon !== undefined) {
          input.avatarIcon = avatarIcon;
        }
        const avatarColor = optionalString(body, "avatarColor");
        if (avatarColor !== undefined) {
          input.avatarColor = avatarColor;
        }
        sendResult(response, await manager.updateWorkspace(requireString(body, "id"), input));
      },
    ],
    [
      "GET /api/agents/workspace/memory",
      async ({ response, query }) => {
        const id = query.get("id") ?? "";
        if (id.length === 0) throw new HttpError(400, "缺少参数：id");
        try {
          sendJson(response, 200, { ok: true, memory: manager.readWorkspaceMemory(id) });
        } catch (error) {
          throw toHttpError(error);
        }
      },
    ],
    [
      "POST /api/agents/workspace/memory/write",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const content = body["content"];
        if (typeof content !== "string") throw new HttpError(400, "缺少参数：content");
        try {
          sendJson(response, 200, { ok: true, memory: manager.writeWorkspaceMemory(requireString(body, "id"), content) });
        } catch (error) {
          throw toHttpError(error);
        }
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
        const effort = optionalString(body, "effort");
        if (effort !== undefined) {
          input.effort = effort;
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
        const effort = optionalString(body, "effort");
        if (effort !== undefined) {
          input.effort = effort;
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
      "POST /api/agents/conversation/restore",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.restoreConversation(requireString(body, "conversationId")));
      },
    ],
    [
      "POST /api/agents/conversation/markSeen",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.markSeen(requireString(body, "conversationId")));
      },
    ],
    [
      "POST /api/agents/conversation/prompt",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const attachmentIds = optionalStringArray(body, "attachmentIds") ?? [];
        sendResult(response, await manager.prompt(requireString(body, "conversationId"), { text: optionalString(body, "text") ?? "", attachmentIds }));
      },
    ],
    [
      "POST /api/agents/conversation/clearQueue",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.clearQueue(requireString(body, "conversationId")));
      },
    ],
    [
      "POST /api/agents/attachment/upload",
      async ({ request, response }) => {
        const body = await readJsonBody(request, ATTACHMENT_LIMITS.uploadBodyBytes);
        const conversationId = requireString(body, "conversationId");
        if (!manager.hasConversation(conversationId)) throw new HttpError(404, "对话不存在");
        try {
          const attachment = await service.attachments.save(conversationId, body);
          sendJson(response, 200, { ok: true, attachment });
        } catch (error) {
          throw toHttpError(error);
        }
      },
    ],
    [
      "GET /api/agents/attachment",
      async ({ response, query }) => {
        const conversationId = query.get("conversationId") ?? "";
        const id = query.get("id") ?? "";
        if (conversationId.length === 0 || id.length === 0) throw new HttpError(400, "缺少参数：conversationId 与 id");
        if (!manager.hasConversation(conversationId)) throw new HttpError(404, "对话不存在");
        const attachment = await service.attachments.resolve(conversationId, id);
        if (attachment === undefined) throw new HttpError(404, "附件不存在");
        sendBinary(response, await service.attachments.read(attachment), attachment.mimeType);
      },
    ],
    [
      "POST /api/agents/attachment/remove",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const removed = await service.attachments.remove(requireString(body, "conversationId"), requireString(body, "id"));
        sendResult(response, removed ? { ok: true } : { ok: false, error: "附件不存在", notFound: true });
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
