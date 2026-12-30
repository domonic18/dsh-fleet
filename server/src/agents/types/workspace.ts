import type { Result } from "./result.js";

export interface WorkspaceRecord {
  id: string;
  path: string;
  name: string;
  addedAt: string;
  pinned?: boolean;
  // 旧版分组字段：界面已无分组，只容忍读入（不再写入、不参与排序）
  group?: string;
  avatarIcon?: string;
  avatarColor?: string;
}

export interface WorkspaceUpdateInput {
  name?: string;
  pinned?: boolean;
  avatarIcon?: string;
  avatarColor?: string;
}

export type WorkspaceResult = Result<{ workspace: WorkspaceRecord; existing?: boolean }>;

// 机器人记忆 = 工作区根 AGENTS.md；claudeMd 描述 CLAUDE.md 是否引用了它
export interface WorkspaceMemoryView {
  path: string;
  exists: boolean;
  content: string;
  claudeMd: { exists: boolean; importsAgents: boolean };
}
