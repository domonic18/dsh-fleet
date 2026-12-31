import type { AgentsStateView } from "../agents/service.js";
import type { WorkspaceView } from "../agents/fs-list.js";
import type { ConversationRecord } from "../agents/types.js";
import { ChannelError } from "./channel.js";
import type { DeviceManager } from "./manager.js";
import { scopeId } from "./scoped-id.js";
import type { DeviceView } from "./types.js";

export interface RemoteWorkspace extends WorkspaceView {
  deviceId: string;
  deviceName: string;
}

export type RemoteCatalogItem = AgentsStateView["catalog"][number] & { deviceId: string };

export interface RemoteSnapshot {
  device: DeviceView;
  workspaces: RemoteWorkspace[];
  conversations: ConversationRecord[];
  pendingRequests: Record<string, number>;
  catalog: RemoteCatalogItem[];
  fetchedAt: number;
}

export function scopeWorkspace(device: DeviceView, workspace: WorkspaceView): RemoteWorkspace {
  return { ...workspace, id: scopeId(device.id, workspace.id), deviceId: device.id, deviceName: device.name };
}

// agentId 也要加前缀：客户端按 conversation.agentId 精确查目录项，不加就会落到本机同名 Agent 上
export function scopeConversation(deviceId: string, conversation: ConversationRecord): ConversationRecord {
  return { ...conversation, id: scopeId(deviceId, conversation.id), workspaceId: scopeId(deviceId, conversation.workspaceId), agentId: scopeId(deviceId, conversation.agentId) };
}

function scopeSnapshot(device: DeviceView, state: AgentsStateView, fetchedAt: number): RemoteSnapshot {
  return {
    device,
    workspaces: state.workspaces.map((workspace) => scopeWorkspace(device, workspace)),
    conversations: state.conversations.map((conversation) => scopeConversation(device.id, conversation)),
    pendingRequests: Object.fromEntries(Object.entries(state.pendingRequests).map(([id, count]) => [scopeId(device.id, id), count])),
    catalog: state.catalog.map((item) => ({ ...item, id: scopeId(device.id, item.id), deviceId: device.id })),
    fetchedAt,
  };
}

export interface RemoteStateOptions {
  devices: DeviceManager;
  localState: () => Promise<AgentsStateView>;
  warn?: (message: string) => void;
  // 单台设备的拉取预算：超时的拉取转后台继续（结果进缓存），不让一台慢设备拖慢每次状态轮询
  budgetMs?: number;
}

// state 聚合：本地 + 各在线设备的远端快照（id 加设备前缀）；设备离线 / 拉取失败用最后一次成功快照
export function createRemoteState(options: RemoteStateOptions) {
  const cache = new Map<string, RemoteSnapshot>();
  const budgetMs = options.budgetMs ?? 1500;

  async function fetchDevice(device: DeviceView): Promise<void> {
    const channel = options.devices.channel(device.id);
    const response = await channel.request("GET", "/api/agents/state");
    if (response.status !== 200) throw new Error(`远端状态返回 ${response.status}`);
    const remote = JSON.parse(response.text) as AgentsStateView;
    // 拉取期间设备可能已被移除：别让死快照回到缓存
    if (!options.devices.list().some((current) => current.id === device.id)) return;
    cache.set(device.id, scopeSnapshot(device, remote, Date.now()));
  }

  async function refresh(device: DeviceView): Promise<void> {
    try {
      await fetchDevice(device);
    } catch (error) {
      // runner 空闲退出后隧道还在：通道连不上就唤醒重连（会重新拉起 runner）
      if (error instanceof ChannelError && error.connection) options.devices.wake(device.id);
      options.warn?.(`设备 ${device.name} 状态拉取失败，沿用缓存快照：${String(error)}`);
    }
  }

  return {
    // 供 fs/git 路径 → 设备映射：只取缓存，不主动拉取
    cachedSnapshots(): RemoteSnapshot[] {
      return [...cache.values()];
    },
    async state(): Promise<AgentsStateView> {
      const local = await options.localState();
      const devices = options.devices.list();
      for (const id of [...cache.keys()]) {
        if (!devices.some((device) => device.id === id)) cache.delete(id); // 已移除的设备：快照不再参与路径映射
      }
      await Promise.all(
        devices
          .filter((device) => device.status === "online")
          .map(async (device) => {
            const pending = refresh(device);
            const timer = new Promise<void>((resolve) => {
              setTimeout(resolve, budgetMs).unref();
            });
            await Promise.race([pending, timer]);
          }),
      );
      const merged: AgentsStateView = {
        ...local,
        workspaces: [...local.workspaces],
        conversations: [...local.conversations],
        pendingRequests: { ...local.pendingRequests },
        catalog: [...local.catalog],
      };
      for (const device of devices) {
        const snapshot = cache.get(device.id);
        if (snapshot === undefined) continue;
        // 设备名用当前值：离线设备的缓存快照可能是改名前拉取的
        merged.workspaces.push(...snapshot.workspaces.map((workspace) => ({ ...workspace, deviceName: device.name })));
        merged.conversations.push(...snapshot.conversations);
        Object.assign(merged.pendingRequests, snapshot.pendingRequests);
        merged.catalog.push(...snapshot.catalog);
      }
      return merged;
    },
  };
}

export type RemoteState = ReturnType<typeof createRemoteState>;
