import type { FeishuAdapter } from "../im/feishu/adapter.js";
import type { ImService } from "../im/service.js";
import { StatusError } from "../shared/errors.js";
import { optionalString, readJsonBody, requireString } from "./body.js";
import { sendJson, sendResult } from "./errors.js";
import { createRouteHandler } from "./route.js";
import type { RouteHandler } from "./route.js";

export interface ImRoutesOptions {
  service: ImService;
  feishu?: FeishuAdapter;
}

// 命令走 JSON POST，查询走 GET；沿用全站安全模型（回环 + Host 校验 + 无 CORS）
export function createImRoutes(options: ImRoutesOptions): RouteHandler {
  const { service, feishu } = options;

  function requireFeishu(): FeishuAdapter {
    if (feishu === undefined) throw new StatusError(503, "飞书通道未启用");
    return feishu;
  }

  function channelOf(body: Record<string, unknown>): string {
    return optionalString(body, "channel") ?? "feishu";
  }

  return createRouteHandler([
    ["GET /api/im/channels", async ({ response }) => {
      sendJson(response, 200, { ok: true, channels: service.channels() });
    }],
    ["GET /api/im/bindings", async ({ response }) => {
      sendJson(response, 200, { ok: true, bindings: service.listBindings() });
    }],
    ["POST /api/im/bindings/create", async ({ request, response }) => {
      const body = await readJsonBody(request);
      sendResult(response, await service.beginPair(channelOf(body), requireString(body, "conversationId")));
    }],
    ["POST /api/im/bindings/remove", async ({ request, response }) => {
      const body = await readJsonBody(request);
      const removed = await service.unbind(channelOf(body), requireString(body, "conversationId"));
      if (!removed) throw new StatusError(404, "该对话未绑定此通道");
      sendJson(response, 200, { ok: true });
    }],
    ["POST /api/im/feishu/register/begin", async ({ response }) => {
      const adapter = requireFeishu();
      try {
        sendJson(response, 200, { ok: true, ...(await adapter.beginRegister()) });
      } catch (error) {
        // 通道缺失是 503（上面已判），走到这里都是与飞书账号服务交互失败
        throw new StatusError(502, error instanceof Error ? error.message : "扫码创建失败");
      }
    }],
    ["POST /api/im/feishu/register/poll", async ({ response }) => {
      sendJson(response, 200, { ok: true, outcome: await requireFeishu().pollRegister() });
    }],
    ["POST /api/im/feishu/disconnect", async ({ response }) => {
      await requireFeishu().disconnect();
      sendJson(response, 200, { ok: true });
    }],
  ]);
}
