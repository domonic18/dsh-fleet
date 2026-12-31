import { memoryTable } from "../agents/memory-table-fixture.js";
import { createDeviceRegistry } from "./registry.js";
import { createDeviceManager } from "./manager.js";
import type { DeviceChannel } from "./channel.js";
import type { RemoteRunner } from "./install.js";
import type { DeviceTunnel } from "./tunnel.js";
import type { DeviceRecord } from "./types.js";

export function fakeTunnel(tail: string[] = []) {
  const handlers: (() => void)[] = [];
  return {
    stopped: false,
    async stop() {
      this.stopped = true;
    },
    onExit(handler: () => void) {
      handlers.push(handler);
    },
    tail: () => [...tail],
    emitExit() {
      for (const handler of handlers.splice(0)) handler();
    },
  } satisfies DeviceTunnel & { stopped: boolean; emitExit(): void };
}

// 等条件成立：夹具里全是立即落地的假实现，条件最多差几个微任务
export async function waitFor(check: () => boolean): Promise<void> {
  for (let tick = 0; tick < 200; tick += 1) {
    if (check()) return;
    await new Promise((resolve) => setImmediate(resolve));
  }
  throw new Error("等待条件超时");
}

export type Healthz = () => Promise<{ status: number; text: string }>;

export const okHealthz: Healthz = async () => ({ status: 200, text: JSON.stringify({ ok: true, version: "0.2.0" }) });

// 设备管理器测试夹具：内存注册表 + 假隧道 + 假通道 + 手动重连计划，零真实进程与网络
export function deviceFixture(
  healthz: Healthz,
  extras: { resolveRemotePort?: (device: DeviceRecord) => Promise<RemoteRunner>; tunnelTail?: string[]; random?: () => number } = {},
) {
  const table = memoryTable<DeviceRecord>();
  const registry = createDeviceRegistry({ table, newId: () => "dev-1", now: () => new Date("2026-12-31T00:00:00Z") });
  const tunnels: ReturnType<typeof fakeTunnel>[] = [];
  const tunnelPorts: number[] = [];
  const scheduled: { fn: () => void; ms: number }[] = [];
  const channel: DeviceChannel = {
    request: async (method, path) => (path === "/api/healthz" ? healthz() : { status: 200, text: "{}" }),
    stream: async () => {
      throw new Error("夹具通道不支持流");
    },
  };
  const manager = createDeviceManager({
    registry,
    version: "0.2.0",
    startTunnel: (_device, remotePort) => {
      tunnelPorts.push(remotePort);
      const tunnel = fakeTunnel(extras.tunnelTail);
      tunnels.push(tunnel);
      return tunnel;
    },
    channelFor: () => channel,
    allocatePort: async () => 41000,
    sleep: () => Promise.resolve(),
    schedule: (fn, ms) => {
      scheduled.push({ fn, ms });
      return () => {
        const index = scheduled.findIndex((entry) => entry.fn === fn);
        if (index >= 0) scheduled.splice(index, 1);
      };
    },
    connectTimeoutMs: 30,
    pollIntervalMs: 1,
    random: extras.random ?? ((): number => 0),
    ...(extras.resolveRemotePort === undefined ? {} : { resolveRemotePort: extras.resolveRemotePort }),
  });
  return { manager, tunnels, scheduled, tunnelPorts };
}
