import type { DeviceManager } from "../devices/manager.js";
import { readSshConfig } from "../devices/ssh-config.js";
import type { SshConfigEntry } from "../devices/ssh-config.js";
import { enumValue, numberValue, optionalString, readJsonBody, requireString } from "./body.js";
import { StatusError } from "../shared/errors.js";
import type { DeviceAuthMethod } from "../devices/types.js";
import { sendJson } from "./errors.js";
import { createRouteHandler } from "./route.js";
import type { RouteHandler } from "./route.js";

const authMethodValue = enumValue<DeviceAuthMethod>(["agent", "identity", "password"]);

// 端口只认 JSON 数字：Number("22") / Number(true) 这类隐式转换会把错类型悄悄放进来
function optionalPort(value: unknown): number {
  const n = numberValue(value, "port");
  if (n === undefined || !Number.isInteger(n)) throw new StatusError(400, "端口须为整数");
  return n;
}

export function createDevicesRoutes(devices: DeviceManager, configReader: () => Promise<SshConfigEntry[]> = readSshConfig): RouteHandler {
  return createRouteHandler([
    ["GET /api/devices/state", async ({ response }) => {
      sendJson(response, 200, { ok: true, devices: devices.list() });
    }],
    ["POST /api/devices/add", async ({ request, response }) => {
      const body = await readJsonBody(request);
      const name = optionalString(body, "name");
      const remoteDir = optionalString(body, "remoteDir");
      const username = optionalString(body, "username");
      const identityFile = optionalString(body, "identityFile");
      const password = optionalString(body, "password");
      const authMethod = authMethodValue(body.authMethod, "authMethod");
      const port = body.port === undefined ? undefined : optionalPort(body.port);
      const device = await devices.add({
        sshHost: requireString(body, "sshHost"),
        ...(name === undefined ? {} : { name }),
        ...(remoteDir === undefined ? {} : { remoteDir }),
        ...(username === undefined ? {} : { username }),
        ...(port === undefined ? {} : { port }),
        ...(authMethod === undefined ? {} : { authMethod }),
        ...(identityFile === undefined ? {} : { identityFile }),
        ...(password === undefined ? {} : { password }),
      });
      sendJson(response, 200, { ok: true, device });
    }],
    ["POST /api/devices/update", async ({ request, response }) => {
      const body = await readJsonBody(request);
      // 字段缺省 = 不改，null = 清空；optionalString 只认字符串，null 要原样透传
      const optional = (key: string): string | null | undefined => (body[key] === undefined ? undefined : body[key] === null ? null : optionalString(body, key));
      const username = optional("username");
      const identityFile = optional("identityFile");
      const password = optional("password");
      const authMethod = authMethodValue(body.authMethod, "authMethod");
      const port = body.port === undefined ? undefined : body.port === null ? null : optionalPort(body.port);
      const device = await devices.update(requireString(body, "id"), {
        ...(body.name === undefined ? {} : { name: requireString(body, "name") }),
        ...(body.sshHost === undefined ? {} : { sshHost: requireString(body, "sshHost") }),
        ...(body.remoteDir === undefined ? {} : { remoteDir: requireString(body, "remoteDir") }),
        ...(username === undefined ? {} : { username }),
        ...(port === undefined ? {} : { port }),
        ...(authMethod === undefined ? {} : { authMethod }),
        ...(identityFile === undefined ? {} : { identityFile }),
        ...(password === undefined ? {} : { password }),
      });
      sendJson(response, 200, { ok: true, device });
    }],
    ["POST /api/devices/rename", async ({ request, response }) => {
      const body = await readJsonBody(request);
      const device = await devices.rename(requireString(body, "id"), requireString(body, "name"));
      sendJson(response, 200, { ok: true, device });
    }],
    ["GET /api/devices/ssh-config", async ({ response }) => {
      const entries = await configReader();
      const existing = devices.list();
      sendJson(response, 200, {
        ok: true,
        entries: entries.map((entry) => ({
          ...entry,
          added: existing.some((device) =>
            device.sshHost === entry.alias ||
            (device.sshHost === entry.host && device.username === entry.username && device.port === entry.port)),
        })),
      });
    }],
    ["POST /api/devices/disconnect", async ({ request, response }) => {
      const body = await readJsonBody(request);
      await devices.disconnect(requireString(body, "id"));
      sendJson(response, 200, { ok: true });
    }],
    ["POST /api/devices/reconnect", async ({ request, response }) => {
      const body = await readJsonBody(request);
      const id = requireString(body, "id");
      devices.get(id);
      // 连接可能耗时数分钟（探测 node、上传 runner）：立即返回，界面按设备状态轮询
      void devices.reconnect(id).catch((error: unknown) => console.error("设备重连失败：", error));
      sendJson(response, 200, { ok: true });
    }],
    ["POST /api/devices/remove", async ({ request, response }) => {
      const body = await readJsonBody(request);
      await devices.remove(requireString(body, "id"));
      sendJson(response, 200, { ok: true });
    }],
  ]);
}
