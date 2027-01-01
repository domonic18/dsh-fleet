import { ATTACHMENT_LIMITS } from "../agents/attachments.js";
import type { AgentsService } from "../agents/service.js";
import type { AgentDirectoryListing, ConfigureConversationInput, CreateConversationInput, WorkspaceUpdateInput } from "../agents/types.js";
import { createAgentsFsRoutes } from "./agents-fs-routes.js";
import { handleAgentsEvents } from "./agents-events.js";
import { boolValue, optionalFields, optionalString, optionalStringArray, readJsonBody, requireBool, requireString, stringValue } from "./body.js";
import { HttpError, sendBinary, sendJson, sendResult } from "./errors.js";
import { createRouteHandler } from "./route.js";
import type { RouteHandler, RouteTable } from "./route.js";

// 路由只做「解析入参 → 调 manager / service → 发响应」；目录快照的聚合在 service.state()

export function createAgentsRoutes(service: AgentsService): RouteHandler {
  const { manager } = service;
  const fsRoutes = createAgentsFsRoutes(service);
  const routes: RouteTable = [
    [
      "GET /api/agents/state",
      async ({ response }) => {
        sendJson(response, 200, await service.state());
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
        const input = optionalFields<WorkspaceUpdateInput>(body, {
          name: stringValue,
          pinned: boolValue,
          avatarIcon: stringValue,
          avatarColor: stringValue,
        });
        sendResult(response, await manager.updateWorkspace(requireString(body, "id"), input));
      },
    ],
    [
      "GET /api/agents/workspace/memory",
      async ({ response, query }) => {
        const id = query.get("id") ?? "";
        if (id.length === 0) throw new HttpError(400, "缺少参数：id");
        sendJson(response, 200, { ok: true, memory: manager.readWorkspaceMemory(id) });
      },
    ],
    [
      "POST /api/agents/workspace/memory/write",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const content = body["content"];
        if (typeof content !== "string") throw new HttpError(400, "缺少参数：content");
        sendJson(response, 200, { ok: true, memory: manager.writeWorkspaceMemory(requireString(body, "id"), content) });
      },
    ],
    [
      "POST /api/agents/conversation/create",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const input: CreateConversationInput = {
          workspaceId: requireString(body, "workspaceId"),
          agentId: requireString(body, "agentId"),
          ...optionalFields<Pick<CreateConversationInput, "model" | "permissionMode" | "effort">>(body, {
            model: stringValue,
            permissionMode: stringValue,
            effort: stringValue,
          }),
        };
        sendResult(response, await manager.createConversation(input));
      },
    ],
    [
      "POST /api/agents/conversation/configure",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        const input = optionalFields<ConfigureConversationInput>(body, {
          model: stringValue,
          permissionMode: stringValue,
          effort: stringValue,
        });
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
        sendJson(response, 200, { ok: true, attachment: await service.attachments.save(conversationId, body) });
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
      "POST /api/agents/native-sessions/list",
      async ({ request, response }) => {
        const workspaceId = requireString(await readJsonBody(request), "workspaceId");
        sendJson(response, 200, { ok: true, sessions: await manager.native.list(workspaceId) });
      },
    ],
    [
      "POST /api/agents/native-sessions/import",
      async ({ request, response }) => {
        const body = await readJsonBody(request);
        sendResult(response, await manager.native.importSession({ workspaceId: requireString(body, "workspaceId"), sessionId: requireString(body, "sessionId") }));
      },
    ],
    [
      "GET /api/agents/events",
      async ({ response, query }) => {
        const conversationId = query.get("conversationId") ?? "";
        // 打开已导入原生会话前先补外部终端新增的增量，快照即含全部已落库事件
        await manager.native.sync(conversationId).catch(() => undefined);
        handleAgentsEvents(response, manager, conversationId);
      },
    ],
  ];
  return createRouteHandler(routes, {
    matches: (pathname) => pathname.startsWith("/api/agents/fs/") || pathname.startsWith("/api/agents/git/"),
    handler: fsRoutes,
  });
}
