import type { DeviceManager } from "../devices/manager.js";
import { readSshConfig } from "../devices/ssh-config.js";
import type { SshConfigEntry } from "../devices/ssh-config.js";
import { optionalString, readJsonBody, requireString } from "./body.js";
import { StatusError } from "../shared/errors.js";
import type { DeviceAuthMethod } from "../devices/types.js";
import { sendJson } from "./errors.js";
import { createRouteHandler } from "./route.js";
import type { RouteHandler } from "./route.js";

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
      const authMethod = optionalString(body, "authMethod");
      const port = body.port === undefined ? undefined : Number(body.port);
      if (port !== undefined && !Number.isInteger(port)) throw new StatusError(400, "端口须为整数");
      const device = await devices.add({
        sshHost: requireString(body, "sshHost"),
        ...(name === undefined ? {} : { name }),
        ...(remoteDir === undefined ? {} : { remoteDir }),
        ...(username === undefined ? {} : { username }),
        ...(port === undefined ? {} : { port }),
        ...(authMethod === undefined ? {} : { authMethod: authMethod as DeviceAuthMethod }),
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
      await devices.reconnect(requireString(body, "id"));
      sendJson(response, 200, { ok: true });
    }],
    ["POST /api/devices/remove", async ({ request, response }) => {
      const body = await readJsonBody(request);
      await devices.remove(requireString(body, "id"));
      sendJson(response, 200, { ok: true });
    }],
  ]);
}
