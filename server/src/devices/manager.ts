import { StatusError } from "../shared/errors.js";
import { PACKAGE_VERSION } from "../shared/version.js";
import { createHttpChannel } from "./channel.js";
import type { DeviceChannel } from "./channel.js";
import { allocateLocalPort, createSshTunnel } from "./tunnel.js";
import type { DeviceTunnel } from "./tunnel.js";
import type { RemoteRunner } from "./install.js";
import type { AddDeviceInput, DeviceRegistry, UpdateDeviceInput } from "./registry.js";
import { DEFAULT_RUNNER_PORT } from "./types.js";
import type { DeviceRecord, DeviceStatus, DeviceView } from "./types.js";

const BACKOFF_MAX_MS = 30_000;
const JITTER_MS = 1000;
// 连续这么多次都没连上过就停在 error，不再无限重试（认证被拒 / 转发被禁等永久性失败要看得见）
const MAX_TUNNEL_ATTEMPTS = 5;

export function reconnectBackoffMs(attempt: number): number {
  return Math.min(1000 * 2 ** attempt, BACKOFF_MAX_MS);
}

interface DeviceRuntime {
  status: DeviceStatus;
  detail: string | undefined;
  localPort: number | undefined;
  token: string | undefined;
  tunnel: DeviceTunnel | undefined;
  cancelReconnect: (() => void) | undefined;
  attempts: number;
  connecting: Promise<void> | undefined;
  // 每次 disconnect / remove 自增：进行中的连接尝试在下一个 await 点发现 epoch 变了就放弃，不会在断开后冒出隧道
  epoch: number;
}

export interface DeviceManagerOptions {
  registry: DeviceRegistry;
  version?: string;
  remotePort?: number;
  // WP2 自动安装：每次连接前确保远端 runner 就绪并返回实际端口与令牌
  resolveRemotePort?: (device: DeviceRecord) => Promise<RemoteRunner>;
  startTunnel?: (device: DeviceRecord, remotePort: number, localPort: number) => DeviceTunnel;
  channelFor?: (localPort: number, token: string | undefined) => DeviceChannel;
  allocatePort?: () => Promise<number>;
  sleep?: (ms: number) => Promise<void>;
  schedule?: (fn: () => void, ms: number) => () => void;
  random?: () => number;
  connectTimeoutMs?: number;
  pollIntervalMs?: number;
}

export function createDeviceManager(options: DeviceManagerOptions) {
  const version = options.version ?? PACKAGE_VERSION;
  const remotePort = options.remotePort ?? DEFAULT_RUNNER_PORT;
  const createTunnel = options.startTunnel ?? ((device, port, localPort) => createSshTunnel({ device, remotePort: port, localPort }));
  const channelFor = options.channelFor ?? ((port: number, token: string | undefined) => createHttpChannel(port, token));
  const random = options.random ?? Math.random;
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
      rt = { status: "offline", detail: undefined, localPort: undefined, token: undefined, tunnel: undefined, cancelReconnect: undefined, attempts: 0, connecting: undefined, epoch: 0 };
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
    // ssh 的真实失败原因（认证被拒 / 转发被禁 / 无 ssh 二进制）只在 stderr 里：没有它就只能盲猜
    const reason = tunnel.tail().at(-1);
    const wasConnecting = rt.status === "connecting";
    rt.connecting = undefined; // 旧尝试的隧道已没了：让它在下个 await 点自行退出，重连不必等它
    rt.status = "offline";
    rt.detail = wasConnecting && reason !== undefined ? `隧道建立失败：${reason}` : "隧道断开，等待重连";
    if (rt.attempts >= MAX_TUNNEL_ATTEMPTS) {
      rt.status = "error";
      rt.detail = `多次重连失败，已停止自动重连${reason === undefined ? "" : `：${reason}`}`;
      return;
    }
    const delay = reconnectBackoffMs(rt.attempts) + Math.floor(random() * JITTER_MS);
    rt.attempts += 1;
    rt.cancelReconnect?.();
    rt.cancelReconnect = schedule(() => {
      void connect(id);
    }, delay);
  }

  // 单飞：同一设备的连接尝试共享一个 Promise；失败落进设备状态（fire-and-forget 的调用不能有未处理 rejection）
  function startConnect(id: string, rt: DeviceRuntime): Promise<void> {
    const epoch = rt.epoch;
    const attempt = doConnect(id, rt, epoch)
      .catch((error: unknown) => {
        if (rt.epoch !== epoch) return; // 已被 disconnect / remove / 更新的重连取代
        rt.status = "error";
        rt.detail = error instanceof Error ? error.message : String(error);
      })
      .finally(() => {
        if (rt.connecting === attempt) rt.connecting = undefined;
      });
    rt.connecting = attempt;
    return attempt;
  }

  function connect(id: string): Promise<void> {
    const rt = runtime(id);
    return rt.connecting ?? startConnect(id, rt);
  }

  // 放弃进行中的尝试并重新发起：旧尝试在下一个 await 点发现 epoch 变了就退出
  function restart(id: string): Promise<void> {
    const rt = runtime(id);
    rt.epoch += 1;
    rt.connecting = undefined;
    rt.attempts = 0;
    rt.status = "connecting";
    rt.detail = undefined;
    return startConnect(id, rt);
  }

  // 停隧道、放弃进行中的尝试（不写注册表）
  async function halt(id: string): Promise<void> {
    const rt = runtime(id);
    rt.epoch += 1;
    rt.connecting = undefined;
    rt.cancelReconnect?.();
    rt.cancelReconnect = undefined;
    await stopTunnel(rt);
    rt.status = "offline";
    rt.detail = undefined;
    rt.attempts = 0;
  }

  async function doConnect(id: string, rt: DeviceRuntime, epoch: number): Promise<void> {
    const record = options.registry.get(id);
    rt.cancelReconnect?.();
    rt.cancelReconnect = undefined;
    await stopTunnel(rt);
    if (rt.epoch !== epoch) return;
    rt.status = "connecting";
    rt.detail = options.resolveRemotePort === undefined ? undefined : "正在准备远端 runner…";
    const remote = options.resolveRemotePort === undefined ? { port: remotePort, token: undefined } : await options.resolveRemotePort(record);
    if (rt.epoch !== epoch) return;
    rt.detail = undefined;
    rt.localPort = await allocatePort();
    if (rt.epoch !== epoch) return;
    const localPort = rt.localPort;
    const tunnel = createTunnel(record, remote.port, localPort);
    rt.tunnel = tunnel;
    rt.token = remote.token;
    tunnel.onExit(() => onTunnelExit(id, tunnel));
    const channel = channelFor(localPort, remote.token);
    const stale = (): boolean => rt.epoch !== epoch || rt.tunnel !== tunnel;
    const deadline = Date.now() + timeoutMs;
    for (;;) {
      if (stale()) return; // 被 remove / reconnect / disconnect 打断
      try {
        const response = await channel.request("GET", "/api/healthz");
        if (stale()) return;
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
        if (stale()) return;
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
    // 编辑连接：连接参数变了就按新参数重连；只改名称 / 远端目录不动隧道；主动断开过的设备保持断开
    async update(id: string, input: UpdateDeviceInput): Promise<DeviceView> {
      const before = options.registry.get(id);
      const record = await options.registry.update(id, input);
      if (connectionChanged(before, record)) {
        if (record.paused === true) await halt(id);
        else void restart(id); // 连接可能耗时数分钟：不阻塞编辑请求，界面按状态轮询
      }
      return view(record);
    },
    async rename(id: string, name: string): Promise<DeviceView> {
      return view(await options.registry.rename(id, name));
    },
    async remove(id: string): Promise<void> {
      const rt = runtime(id);
      rt.epoch += 1;
      rt.connecting = undefined;
      rt.cancelReconnect?.();
      await stopTunnel(rt);
      runtimes.delete(id);
      await options.registry.remove(id);
    },
    // 服务启动时把已添加且未被主动断开的设备都连上（失败落设备状态，不阻塞启动）
    connectAll(): void {
      for (const record of options.registry.list()) {
        const status = runtime(record.id).status;
        if (record.paused !== true && (status === "offline" || status === "error")) void connect(record.id);
      }
    },
    // 主动断开：停隧道、取消重连计划，设备记录与远端 runner 保留（runner 空闲自行休眠）；重启后也不自动连
    async disconnect(id: string): Promise<void> {
      await options.registry.setPaused(id, true);
      await halt(id);
    },
    async reconnect(id: string): Promise<void> {
      await options.registry.setPaused(id, false);
      await restart(id);
    },
    // 通道撞上连接级失败（runner 空闲退出 / 转发断掉 / 令牌失效）时调用：隧道还在但后端没了，按重连处理
    wake(id: string): void {
      const rt = runtime(id);
      if (rt.status !== "online" || rt.connecting !== undefined) return;
      rt.status = "connecting";
      rt.detail = "远端 runner 无响应，正在重连…";
      void connect(id);
    },
    // WP3 聚合代理的请求出口：仅在线设备可取通道
    channel(id: string): DeviceChannel {
      const rt = runtime(id);
      if (rt.status !== "online" || rt.localPort === undefined) throw new StatusError(409, "设备不在线");
      return channelFor(rt.localPort, rt.token);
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

function connectionChanged(a: DeviceRecord, b: DeviceRecord): boolean {
  return a.sshHost !== b.sshHost || a.username !== b.username || a.port !== b.port || a.authMethod !== b.authMethod || a.identityFile !== b.identityFile || a.password !== b.password;
}

export type DeviceManager = ReturnType<typeof createDeviceManager>;
