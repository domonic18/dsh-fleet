import { memoryTable } from "../agents/memory-table-fixture.js";
import { createDeviceRegistry } from "./registry.js";
import { createDeviceManager } from "./manager.js";
import type { DeviceChannel } from "./channel.js";
import type { DeviceTunnel } from "./tunnel.js";
import type { DeviceRecord } from "./types.js";

export function fakeTunnel() {
  const handlers: (() => void)[] = [];
  return {
    stopped: false,
    async stop() {
      this.stopped = true;
    },
    onExit(handler: () => void) {
      handlers.push(handler);
    },
    tail: () => [] as string[],
    emitExit() {
      for (const handler of handlers.splice(0)) handler();
    },
  } satisfies DeviceTunnel & { stopped: boolean; emitExit(): void };
}

export type Healthz = () => Promise<{ status: number; text: string }>;

export const okHealthz: Healthz = async () => ({ status: 200, text: JSON.stringify({ ok: true, version: "0.2.0" }) });

// 设备管理器测试夹具：内存注册表 + 假隧道 + 假通道 + 手动重连计划，零真实进程与网络
export function deviceFixture(healthz: Healthz, extras: { resolveRemotePort?: (device: DeviceRecord) => Promise<number> } = {}) {
  const table = memoryTable<DeviceRecord>();
  const registry = createDeviceRegistry({ table, newId: () => "dev-1", now: () => new Date("2026-12-31T00:00:00Z") });
  const tunnels: ReturnType<typeof fakeTunnel>[] = [];
  const tunnelPorts: number[] = [];
  const scheduled: { fn: () => void; ms: number }[] = [];
  const channel: DeviceChannel = {
    request: async () => healthz(),
    stream: async () => {
      throw new Error("夹具通道不支持流");
    },
  };
  const manager = createDeviceManager({
    registry,
    version: "0.2.0",
    startTunnel: (_device, remotePort) => {
      tunnelPorts.push(remotePort);
      const tunnel = fakeTunnel();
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
    ...(extras.resolveRemotePort === undefined ? {} : { resolveRemotePort: extras.resolveRemotePort }),
  });
  return { manager, tunnels, scheduled, tunnelPorts };
}
