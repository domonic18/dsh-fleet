import type { AgentsStateView } from "../agents/service.js";
import type { WorkspaceView } from "../agents/fs-list.js";
import type { ConversationRecord } from "../agents/types.js";
import type { DeviceManager } from "./manager.js";
import { scopeId } from "./scoped-id.js";
import type { DeviceView } from "./types.js";

export interface RemoteWorkspace extends WorkspaceView {
  deviceId: string;
  deviceName: string;
}

export interface RemoteSnapshot {
  device: DeviceView;
  workspaces: RemoteWorkspace[];
  conversations: ConversationRecord[];
  pendingRequests: Record<string, number>;
  catalog: AgentsStateView["catalog"];
  fetchedAt: number;
}

export function scopeWorkspace(device: DeviceView, workspace: WorkspaceView): RemoteWorkspace {
  return { ...workspace, id: scopeId(device.id, workspace.id), deviceId: device.id, deviceName: device.name };
}

export function scopeConversation(deviceId: string, conversation: ConversationRecord): ConversationRecord {
  return { ...conversation, id: scopeId(deviceId, conversation.id), workspaceId: scopeId(deviceId, conversation.workspaceId) };
}

function scopeSnapshot(device: DeviceView, state: AgentsStateView, fetchedAt: number): RemoteSnapshot {
  return {
    device,
    workspaces: state.workspaces.map((workspace) => scopeWorkspace(device, workspace)),
    conversations: state.conversations.map((conversation) => scopeConversation(device.id, conversation)),
    pendingRequests: Object.fromEntries(Object.entries(state.pendingRequests).map(([id, count]) => [scopeId(device.id, id), count])),
    catalog: state.catalog.map((item) => ({ ...item, id: scopeId(device.id, item.id) })),
    fetchedAt,
  };
}

export interface RemoteStateOptions {
  devices: DeviceManager;
  localState: () => Promise<AgentsStateView>;
  warn?: (message: string) => void;
}

// state 聚合：本地 + 各在线设备的远端快照（id 加设备前缀）；设备离线 / 拉取失败用最后一次成功快照
export function createRemoteState(options: RemoteStateOptions) {
  const cache = new Map<string, RemoteSnapshot>();

  async function fetchDevice(device: DeviceView): Promise<void> {
    const channel = options.devices.channel(device.id);
    const response = await channel.request("GET", "/api/agents/state");
    const remote = JSON.parse(response.text) as AgentsStateView;
    cache.set(device.id, scopeSnapshot(device, remote, Date.now()));
  }

  return {
    // 供 fs/git 路径 → 设备映射：只取缓存，不主动拉取
    cachedSnapshots(): RemoteSnapshot[] {
      return [...cache.values()];
    },
    async state(): Promise<AgentsStateView> {
      const local = await options.localState();
      const devices = options.devices.list();
      await Promise.all(
        devices
          .filter((device) => device.status === "online")
          .map(async (device) => {
            try {
              await fetchDevice(device);
            } catch (error) {
              options.warn?.(`设备 ${device.name} 状态拉取失败，沿用缓存快照：${String(error)}`);
            }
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
        merged.workspaces.push(...snapshot.workspaces);
        merged.conversations.push(...snapshot.conversations);
        Object.assign(merged.pendingRequests, snapshot.pendingRequests);
        merged.catalog.push(...snapshot.catalog);
      }
      return merged;
    },
  };
}

export type RemoteState = ReturnType<typeof createRemoteState>;
