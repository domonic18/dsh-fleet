export interface WorkspaceRecord {
  id: string;
  path: string;
  name: string;
  addedAt: string;
  pinned?: boolean;
  group?: string;
  avatarIcon?: string;
  avatarColor?: string;
}

export interface WorkspaceUpdateInput {
  name?: string;
  pinned?: boolean;
  group?: string;
  avatarIcon?: string;
  avatarColor?: string;
}

export interface WorkspaceResult {
  ok: boolean;
  error?: string;
  notFound?: boolean;
  existing?: boolean;
  workspace?: WorkspaceRecord;
}

// 机器人记忆 = 工作区根 AGENTS.md；claudeMd 描述 CLAUDE.md 是否引用了它
export interface WorkspaceMemoryView {
  path: string;
  exists: boolean;
  content: string;
  claudeMd: { exists: boolean; importsAgents: boolean };
}
