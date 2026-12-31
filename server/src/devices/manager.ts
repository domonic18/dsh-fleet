import { StatusError } from "../shared/errors.js";
import { PACKAGE_VERSION } from "../shared/version.js";
import { createHttpChannel } from "./channel.js";
import type { DeviceChannel } from "./channel.js";
import { allocateLocalPort, createSshTunnel } from "./tunnel.js";
import type { DeviceTunnel } from "./tunnel.js";
import type { AddDeviceInput, DeviceRegistry } from "./registry.js";
import { DEFAULT_RUNNER_PORT } from "./types.js";
import type { DeviceRecord, DeviceStatus, DeviceView } from "./types.js";

const BACKOFF_MAX_MS = 30_000;

export function reconnectBackoffMs(attempt: number): number {
  return Math.min(1000 * 2 ** attempt, BACKOFF_MAX_MS);
}

interface DeviceRuntime {
  status: DeviceStatus;
  detail: string | undefined;
  localPort: number | undefined;
  tunnel: DeviceTunnel | undefined;
  cancelReconnect: (() => void) | undefined;
  attempts: number;
  connecting: Promise<void> | undefined;
}

export interface DeviceManagerOptions {
  registry: DeviceRegistry;
  version?: string;
  remotePort?: number;
  // WP2 自动安装：每次连接前确保远端 runner 就绪并返回实际端口
  resolveRemotePort?: (device: DeviceRecord) => Promise<number>;
  startTunnel?: (device: DeviceRecord, remotePort: number, localPort: number) => DeviceTunnel;
  channelFor?: (localPort: number) => DeviceChannel;
  allocatePort?: () => Promise<number>;
  sleep?: (ms: number) => Promise<void>;
  schedule?: (fn: () => void, ms: number) => () => void;
  connectTimeoutMs?: number;
  pollIntervalMs?: number;
}

export function createDeviceManager(options: DeviceManagerOptions) {
  const version = options.version ?? PACKAGE_VERSION;
  const remotePort = options.remotePort ?? DEFAULT_RUNNER_PORT;
  const createTunnel = options.startTunnel ?? ((device, port, localPort) => createSshTunnel({ device, remotePort: port, localPort }));
  const channelFor = options.channelFor ?? createHttpChannel;
  const allocatePort = options.allocatePort ?? allocateLocalPort;
  const sleep = options.sleep ?? ((ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms)));
  const schedule = options.schedule ?? ((fn: () => void, ms: number) => {
    const timer = setTimeout(fn, ms);
    timer.unref();
    return () => clearTimeout(timer);
  });
  const timeoutMs = options.connectTimeoutMs ?? 15_000;
  const pollMs = options.pollIntervalMs ?? 500;
  const runtimes = new Map<string, DeviceRuntime>();

  function runtime(id: string): DeviceRuntime {
    let rt = runtimes.get(id);
    if (rt === undefined) {
      rt = { status: "offline", detail: undefined, localPort: undefined, tunnel: undefined, cancelReconnect: undefined, attempts: 0, connecting: undefined };
      runtimes.set(id, rt);
    }
    return rt;
  }

  function view(record: DeviceRecord): DeviceView {
    const rt = runtime(record.id);
    // 密码绝不下发（UI 与日志都只能见 DeviceView）
    const { password: _password, ...safe } = record;
    void _password;
    return { ...safe, status: rt.status, ...(rt.detail === undefined ? {} : { detail: rt.detail }), ...(rt.localPort === undefined ? {} : { localPort: rt.localPort }) };
  }

  async function stopTunnel(rt: DeviceRuntime): Promise<void> {
    const tunnel = rt.tunnel;
    rt.tunnel = undefined;
    await tunnel?.stop();
  }

  function onTunnelExit(id: string, tunnel: DeviceTunnel): void {
    const rt = runtime(id);
    if (rt.tunnel !== tunnel) return; // 主动 stop 或已被新隧道替换
    rt.tunnel = undefined;
    if (rt.status !== "online" && rt.status !== "connecting") return;
    rt.status = "offline";
    rt.detail = "隧道断开，等待重连";
    const delay = reconnectBackoffMs(rt.attempts);
    rt.attempts += 1;
    rt.cancelReconnect?.();
    rt.cancelReconnect = schedule(() => {
      void connect(id);
    }, delay);
  }

  // 单飞：同一设备的连接尝试共享一个 Promise
  async function connect(id: string): Promise<void> {
    const rt = runtime(id);
    rt.connecting ??= doConnect(id, rt)
      .catch((error: unknown) => {
        // fire-and-forget 的 connect 不能有未处理 rejection：失败落进设备状态
        rt.status = "error";
        rt.detail = error instanceof Error ? error.message : String(error);
      })
      .finally(() => {
        rt.connecting = undefined;
      });
    return rt.connecting;
  }

  async function doConnect(id: string, rt: DeviceRuntime): Promise<void> {
    const record = options.registry.get(id);
    rt.cancelReconnect?.();
    rt.cancelReconnect = undefined;
    await stopTunnel(rt);
    rt.status = "connecting";
    rt.detail = options.resolveRemotePort === undefined ? undefined : "正在准备远端 runner…";
    const port = options.resolveRemotePort === undefined ? remotePort : await options.resolveRemotePort(record);
    rt.detail = undefined;
    rt.localPort = await allocatePort();
    const localPort = rt.localPort;
    const tunnel = createTunnel(record, port, localPort);
    rt.tunnel = tunnel;
    tunnel.onExit(() => onTunnelExit(id, tunnel));
    const channel = channelFor(localPort);
    const deadline = Date.now() + timeoutMs;
    for (;;) {
      if (rt.tunnel !== tunnel) return; // 被 remove / reconnect 打断
      try {
        const response = await channel.request("GET", "/api/healthz");
        const body = JSON.parse(response.text) as { ok?: boolean; version?: string };
        if (response.status === 200 && body.ok === true) {
          if (body.version !== version) {
            rt.status = "error";
            rt.detail = `远端 runner 版本不符（远端 ${body.version ?? "未知"}，本机 ${version}）`;
            await stopTunnel(rt);
            return;
          }
          rt.status = "online";
          rt.detail = undefined;
          rt.attempts = 0;
          return;
        }
      } catch {
        // 转发尚未就绪 / runner 未启动：轮询到超时
      }
      if (Date.now() >= deadline) {
        if (rt.tunnel !== tunnel) return;
        rt.status = "error";
        rt.detail = "远端 runner 不可达（未安装或未启动）";
        await stopTunnel(rt);
        return;
      }
      await sleep(pollMs);
    }
  }

  return {
    list: (): DeviceView[] => options.registry.list().map(view),
    get(id: string): DeviceView {
      return view(options.registry.get(id));
    },
    async add(input: AddDeviceInput): Promise<DeviceView> {
      const record = await options.registry.add(input);
      void connect(record.id);
      return view(record);
    },
    async rename(id: string, name: string): Promise<DeviceView> {
      return view(await options.registry.rename(id, name));
    },
    async remove(id: string): Promise<void> {
      const rt = runtime(id);
      rt.cancelReconnect?.();
      await stopTunnel(rt);
      runtimes.delete(id);
      await options.registry.remove(id);
    },
    // 主动断开：停隧道、取消重连计划，设备记录与远端 runner 保留（ runner 空闲自行休眠）
    async disconnect(id: string): Promise<void> {
      options.registry.get(id);
      const rt = runtime(id);
      rt.cancelReconnect?.();
      rt.cancelReconnect = undefined;
      await stopTunnel(rt);
      rt.status = "offline";
      rt.detail = undefined;
      rt.attempts = 0;
    },
    async reconnect(id: string): Promise<void> {
      options.registry.get(id);
      const rt = runtime(id);
      rt.attempts = 0;
      await connect(id);
    },
    // WP3 聚合代理的请求出口：仅在线设备可取通道
    channel(id: string): DeviceChannel {
      const rt = runtime(id);
      if (rt.status !== "online" || rt.localPort === undefined) throw new StatusError(409, "设备不在线");
      return channelFor(rt.localPort);
    },
    async dispose(): Promise<void> {
      for (const rt of runtimes.values()) {
        rt.cancelReconnect?.();
        await stopTunnel(rt);
        rt.status = "offline";
      }
    },
  };
}

export type DeviceManager = ReturnType<typeof createDeviceManager>;
