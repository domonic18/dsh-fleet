import { createDeviceConnector } from "./connection-controller.js";
import type { DeviceConnectorOptions } from "./connection-controller.js";
import type { DeviceChannel } from "./channel.js";
import type { AddDeviceInput, DeviceRegistry, UpdateDeviceInput } from "./registry.js";
import type { DeviceRecord, DeviceView } from "./types.js";

export { reconnectBackoffMs } from "../shared/backoff.js";

export interface DeviceManagerOptions extends Omit<DeviceConnectorOptions, "getRecord"> {
  registry: DeviceRegistry;
}

// 设备 CRUD 与连接状态门面：隧道生命周期、重连与 epoch 守卫在 connection-controller.ts
export function createDeviceManager(options: DeviceManagerOptions) {
  const connector = createDeviceConnector({ ...options, getRecord: (id) => options.registry.get(id) });

  function view(record: DeviceRecord): DeviceView {
    const st = connector.statusOf(record.id);
    // 密码绝不下发（UI 与日志都只能见 DeviceView）
    const { password: _password, ...safe } = record;
    void _password;
    return {
      ...safe,
      status: st.status,
      ...(st.detail === undefined ? {} : { detail: st.detail }),
      ...(st.localPort === undefined ? {} : { localPort: st.localPort }),
    };
  }

  return {
    list: (): DeviceView[] => options.registry.list().map(view),
    get(id: string): DeviceView {
      return view(options.registry.get(id));
    },
    async add(input: AddDeviceInput): Promise<DeviceView> {
      const record = await options.registry.add(input);
      void connector.connect(record.id);
      return view(record);
    },
    // 编辑连接：连接参数变了就按新参数重连；只改名称 / 远端目录不动隧道；主动断开过的设备保持断开
    async update(id: string, input: UpdateDeviceInput): Promise<DeviceView> {
      const before = options.registry.get(id);
      const record = await options.registry.update(id, input);
      if (connectionChanged(before, record)) {
        if (record.paused === true) await connector.halt(id);
        else void connector.restart(id); // 连接可能耗时数分钟：不阻塞编辑请求，界面按状态轮询
      }
      return view(record);
    },
    async rename(id: string, name: string): Promise<DeviceView> {
      return view(await options.registry.rename(id, name));
    },
    async remove(id: string): Promise<void> {
      await connector.remove(id);
      await options.registry.remove(id);
    },
    // 服务启动时把已添加且未被主动断开的设备都连上（失败落设备状态，不阻塞启动）
    connectAll(): void {
      connector.connectAll(options.registry.list());
    },
    // 主动断开：停隧道、取消重连计划，设备记录与远端 runner 保留；重启后也不自动连
    async disconnect(id: string): Promise<void> {
      await options.registry.setPaused(id, true);
      await connector.halt(id);
    },
    async reconnect(id: string): Promise<void> {
      await options.registry.setPaused(id, false);
      await connector.restart(id);
    },
    wake(id: string): void {
      connector.wake(id);
    },
    channel(id: string): DeviceChannel {
      return connector.channel(id);
    },
    dispose(): Promise<void> {
      return connector.dispose();
    },
  };
}

function connectionChanged(a: DeviceRecord, b: DeviceRecord): boolean {
  return (
    a.sshHost !== b.sshHost ||
    a.username !== b.username ||
    a.port !== b.port ||
    a.authMethod !== b.authMethod ||
    a.identityFile !== b.identityFile ||
    a.password !== b.password
  );
}

export type DeviceManager = ReturnType<typeof createDeviceManager>;
