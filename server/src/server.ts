import { createServer } from "node:http";
import type { IncomingMessage, Server, ServerResponse } from "node:http";
import type { AgentsService } from "./agents/service.js";
import { DshRpcError } from "./dsh-client/envelope.js";
import { createAgentsRoutes } from "./http/agents-routes.js";
import type { DeviceManager } from "./devices/manager.js";
import type { DshBridge } from "./http/dsh-bridge.js";
import { toHttpError } from "./http/dsh-rpc.js";
import { createRemoteProxy } from "./http/remote-proxy.js";
import { createRemoteState } from "./devices/remote-state.js";
import { createDevicesRoutes } from "./http/devices-routes.js";
import { createDshRoutes } from "./http/dsh-routes.js";
import { createImRoutes } from "./http/im-routes.js";
import type { ImRoutesOptions } from "./http/im-routes.js";
import { fail, sendJson } from "./http/errors.js";
import { createStaticHandler } from "./http/static.js";
import { RUNNER_TOKEN_HEADER, tokenMatches } from "./runner/token.js";
import { StatusError } from "./shared/errors.js";
import { APP_COMMIT, PACKAGE_VERSION } from "./shared/version.js";

const HOST_PATTERN = /^(127\.0\.0\.1|localhost)(:\d+)?$/;

export interface FleetServerOptions {
  agents?: AgentsService;
  dsh?: DshBridge;
  devices?: DeviceManager;
  // IM 通道：非 runner 模式接入；含飞书适配器时才开放扫码注册路由
  im?: ImRoutesOptions;
  sshConfigReader?: () => Promise<import("./devices/ssh-config.js").SshConfigEntry[]>;
  staticDir?: string;
  // runner 的空闲休眠记账：每个请求（含 SSE 建立）都算一次活动
  onRequest?: () => void;
  // runner / 桌面原生模式设置：回环端口上的所有 /api（healthz 除外）都要带这个令牌；静态页不要求
  token?: string;
}

export function createFleetServer(options: FleetServerOptions = {}): Server {
  const staticHandler = createStaticHandler(options.staticDir);
  const agentsRoutes = options.agents === undefined ? undefined : createAgentsRoutes(options.agents);
  const dshRoutes = options.dsh === undefined ? undefined : createDshRoutes(options.dsh);
  const devicesRoutes = options.devices === undefined ? undefined : createDevicesRoutes(options.devices, options.sshConfigReader);
  const imRoutes = options.im === undefined ? undefined : createImRoutes(options.im);
  const remoteProxy =
    options.agents !== undefined && options.devices !== undefined && agentsRoutes !== undefined
      ? createRemoteProxy({ devices: options.devices, remoteState: createRemoteState({ devices: options.devices, localState: options.agents.state }), localRoutes: agentsRoutes })
      : undefined;
  const server = createServer((request, response) => {
    handle(request, response).catch((error: unknown) => {
      if (response.headersSent) {
        response.destroy();
        return;
      }
      if (error instanceof StatusError) {
        fail(response, error.status, error.message);
        return;
      }
      // 宿主（dsh 引擎）错误码 → HTTP 状态与文案，映射表在 http/dsh-rpc.ts
      if (error instanceof DshRpcError) {
        const mapped = toHttpError(error);
        fail(response, mapped.status, mapped.message);
        return;
      }
      console.error("未处理异常：", error);
      fail(response, 500, "服务器内部错误");
    });
  });
  return server;

  async function handle(request: IncomingMessage, response: ServerResponse): Promise<void> {
    const method = request.method ?? "GET";
    const url = new URL(request.url ?? "/", "http://localhost");
    options.onRequest?.();
    const { pathname } = url;
    if (!HOST_PATTERN.test(String(request.headers.host ?? ""))) {
      fail(response, 403, "Host 不被允许");
      return;
    }
    if (pathname === "/api/healthz") {
      sendJson(response, 200, { ok: true, version: PACKAGE_VERSION, ...(APP_COMMIT === undefined ? {} : { commit: APP_COMMIT }) });
      return;
    }
    if (options.token !== undefined && pathname.startsWith("/api/") && !tokenMatches(request.headers[RUNNER_TOKEN_HEADER], options.token)) {
      fail(response, 401, "设备令牌不符");
      return;
    }
    if (pathname === "/api/agents" || pathname.startsWith("/api/agents/")) {
      if (agentsRoutes === undefined) {
        fail(response, 503, "外部 Agent 服务未启用");
        return;
      }
      if (remoteProxy !== undefined) {
        await remoteProxy.handle(request, response, pathname, url.searchParams);
        return;
      }
      await agentsRoutes.handle(request, response, pathname, url.searchParams);
      return;
    }
    if (pathname === "/api/devices" || pathname.startsWith("/api/devices/")) {
      if (devicesRoutes === undefined) {
        fail(response, 503, "设备管理未启用");
        return;
      }
      await devicesRoutes.handle(request, response, pathname, url.searchParams);
      return;
    }
    if (pathname === "/api/im" || pathname.startsWith("/api/im/")) {
      if (imRoutes === undefined) {
        fail(response, 503, "IM 通道未启用");
        return;
      }
      await imRoutes.handle(request, response, pathname, url.searchParams);
      return;
    }
    if (pathname === "/api/dsh" || pathname.startsWith("/api/dsh/")) {
      if (dshRoutes === undefined) {
        fail(response, 503, "dsh 引擎未接入");
        return;
      }
      await dshRoutes.handle(request, response, pathname, url.searchParams);
      return;
    }
    if (pathname.startsWith("/api/")) {
      fail(response, 404, "not found");
      return;
    }
    if (method === "GET" || method === "HEAD") {
      staticHandler.handle(request, response, pathname);
      return;
    }
    fail(response, 404, "not found");
  }
}

export function listen(server: Server, port = 0) {
  return new Promise<URL>((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, "127.0.0.1", () => {
      const address = server.address();
      if (address === null || typeof address === "string") {
        reject(new Error("服务器未取得监听端口"));
        return;
      }
      resolve(new URL(`http://127.0.0.1:${address.port}`));
    });
  });
}
