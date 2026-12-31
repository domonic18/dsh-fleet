import { afterEach, describe, expect, it } from "vitest";
import type { Server } from "node:http";
import { deviceFixture, okHealthz, waitFor } from "../devices/devices-fixture.js";
import { createFleetServer, listen } from "../server.js";

const cleanups: (() => Promise<void>)[] = [];
afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
});

async function startDevicesServer() {
  const { manager } = deviceFixture(okHealthz);
  const server = createFleetServer({
    devices: manager,
    sshConfigReader: async () => [
      { alias: "nas", host: "nas.lan", username: "deploy", port: 2222, identityFile: "~/.ssh/id_ed25519" },
      { alias: "gpu-box", host: "gpu-box" },
    ],
  });
  const base = await listen(server);
  cleanups.push(async () => {
    server.closeAllConnections();
    await new Promise<void>((resolve) => server.close(() => resolve()));
  });
  return { base, manager };
}

async function post(base: URL, path: string, body: unknown) {
  const response = await fetch(new URL(path, base), {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
  return { status: response.status, json: (await response.json()) as Record<string, unknown> };
}

describe("devices 路由", () => {
  it("添加 → 重连 → 状态在线 → 重命名 → 移除", async () => {
    const { base, manager } = await startDevicesServer();
    const added = await post(base, "/api/devices/add", { sshHost: "nas", name: "家里的服务器" });
    expect(added.status).toBe(200);
    expect(added.json.ok).toBe(true);
    const device = added.json.device as { id: string; name: string };
    expect(device.name).toBe("家里的服务器");

    // 重连立即返回（连接在后台进行），状态轮询到 online
    expect((await post(base, "/api/devices/reconnect", { id: device.id })).status).toBe(200);
    await waitFor(() => manager.get(device.id).status === "online");
    const state = await fetch(new URL("/api/devices/state", base));
    const snapshot = (await state.json()) as { ok: boolean; devices: { id: string; status: string }[] };
    expect(snapshot.ok).toBe(true);
    expect(snapshot.devices).toHaveLength(1);
    expect(snapshot.devices[0]).toMatchObject({ id: device.id, status: "online", localPort: 41000 });

    const renamed = await post(base, "/api/devices/rename", { id: device.id, name: "新名字" });
    expect((renamed.json.device as { name: string }).name).toBe("新名字");

    const updated = await post(base, "/api/devices/update", { id: device.id, name: "新名字 2", port: 2222, username: null });
    expect(updated.status).toBe(200);
    expect(updated.json.device).toMatchObject({ name: "新名字 2", port: 2222 });
    expect((updated.json.device as { username?: string }).username).toBeUndefined();
    expect((await post(base, "/api/devices/update", { id: device.id, authMethod: "identity" })).status).toBe(400);
    expect((await post(base, "/api/devices/update", { id: device.id, port: 1.5 })).status).toBe(400);
    expect((await post(base, "/api/devices/update", { id: device.id, port: "22" })).status).toBe(400);
    expect((await post(base, "/api/devices/add", { sshHost: "gpu-box", port: true })).status).toBe(400);
    await waitFor(() => manager.get(device.id).status === "online"); // 改端口触发的重连已落地

    const config = await fetch(new URL("/api/devices/ssh-config", base));
    const configBody = (await config.json()) as { entries: { alias: string; added: boolean }[] };
    expect(configBody.entries).toEqual([
      { alias: "nas", host: "nas.lan", username: "deploy", port: 2222, identityFile: "~/.ssh/id_ed25519", added: true },
      { alias: "gpu-box", host: "gpu-box", added: false },
    ]);

    expect((await post(base, "/api/devices/disconnect", { id: device.id })).status).toBe(200);
    expect(manager.get(device.id).status).toBe("offline");
    expect(manager.get(device.id).paused).toBe(true);
    expect((await post(base, "/api/devices/disconnect", { id: "missing" })).status).toBe(404);

    expect((await post(base, "/api/devices/remove", { id: device.id })).status).toBe(200);
    const empty = await fetch(new URL("/api/devices/state", base));
    expect(((await empty.json()) as { devices: unknown[] }).devices).toEqual([]);
  });

  it("重复别名 409、坏别名 400、未知设备 404", async () => {
    const { base } = await startDevicesServer();
    await post(base, "/api/devices/add", { sshHost: "nas" });
    expect((await post(base, "/api/devices/add", { sshHost: "nas" })).status).toBe(409);
    expect((await post(base, "/api/devices/add", { sshHost: "bad alias" })).status).toBe(400);
    expect((await post(base, "/api/devices/reconnect", { id: "missing" })).status).toBe(404);
    expect((await post(base, "/api/devices/remove", { id: "missing" })).status).toBe(404);
  });

  it("未注入设备管理时 503", async () => {
    const server: Server = createFleetServer({});
    const base = await listen(server);
    cleanups.push(async () => {
      server.closeAllConnections();
      await new Promise<void>((resolve) => server.close(() => resolve()));
    });
    const response = await fetch(new URL("/api/devices/state", base));
    expect(response.status).toBe(503);
  });
});
