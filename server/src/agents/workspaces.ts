import { normalizeWorkspacePath, workspaceId, workspaceName } from "./store-records.js";
import type { AgentsStore, MutationResult, WorkspaceMemoryView, WorkspaceRecord, WorkspaceResult, WorkspaceUpdateInput } from "./types.js";
import { readMemory, WorkspaceMemoryError, writeMemory } from "./workspace-memory.js";

const MAX_NAME = 200;
const MAX_GROUP = 24;
const AVATAR_ICON = /^[a-z][a-z0-9_]{0,23}$/;
const AVATAR_COLOR = /^#[0-9a-f]{6}$/;

export interface WorkspaceCrudDeps {
  store: AgentsStore;
  iso(): string;
  deleteConversation(conversationId: string): Promise<MutationResult>;
}

export interface WorkspaceCrud {
  listWorkspaces(): WorkspaceRecord[];
  addWorkspace(inputPath: string): Promise<WorkspaceResult>;
  updateWorkspace(id: string, input: WorkspaceUpdateInput): Promise<WorkspaceResult>;
  removeWorkspace(id: string): Promise<MutationResult>;
  readWorkspaceMemory(id: string): WorkspaceMemoryView;
  writeWorkspaceMemory(id: string, content: string): WorkspaceMemoryView;
}

export function createWorkspaceCrud(deps: WorkspaceCrudDeps): WorkspaceCrud {
  const { store, iso, deleteConversation } = deps;

  // 排序：置顶 → 分组（组按首成员出现序）→ 其余，段内保持 addedAt 序
  function listWorkspaces(): WorkspaceRecord[] {
    const byAdded = [...store.listWorkspaces()].sort((a, b) => a.addedAt.localeCompare(b.addedAt));
    const pinned = byAdded.filter((record) => record.pinned === true);
    const rest = byAdded.filter((record) => record.pinned !== true);
    const groups = new Set<string>();
    for (const record of rest) {
      if (record.group !== undefined) groups.add(record.group);
    }
    const grouped = [...groups].flatMap((group) => rest.filter((record) => record.group === group));
    const others = rest.filter((record) => record.group === undefined);
    return [...pinned, ...grouped, ...others];
  }

  async function addWorkspace(inputPath: string): Promise<WorkspaceResult> {
    const path = normalizeWorkspacePath(inputPath);
    if (path === undefined) return { ok: false, error: "路径须为绝对路径" };
    const existing = store.findWorkspaceByPath(path);
    if (existing !== undefined) return { ok: true, workspace: existing, existing: true };
    const workspace: WorkspaceRecord = { id: workspaceId(path), path, name: workspaceName(path), addedAt: iso() };
    try {
      await store.putWorkspace(workspace);
    } catch {
      return { ok: false, error: "工作区写入失败" };
    }
    return { ok: true, workspace };
  }

  async function updateWorkspace(id: string, input: WorkspaceUpdateInput): Promise<WorkspaceResult> {
    const workspace = store.getWorkspace(id);
    if (workspace === undefined) return { ok: false, error: "工作区不存在", notFound: true };
    const updated = { ...workspace };
    if (input.name !== undefined) {
      const name = input.name.trim();
      if (name.length === 0 || name.length > MAX_NAME) return { ok: false, error: "工作区名称须为 1-200 字符" };
      updated.name = name;
    }
    if (input.pinned !== undefined) {
      if (input.pinned) updated.pinned = true;
      else delete updated.pinned;
    }
    if (input.group !== undefined) {
      const group = input.group.trim();
      if (group.length > MAX_GROUP) return { ok: false, error: "分组名须为 1-24 字符" };
      if (group.length === 0) delete updated.group;
      else updated.group = group;
    }
    if (input.avatarIcon !== undefined) {
      const icon = input.avatarIcon.trim();
      if (icon.length === 0) delete updated.avatarIcon;
      else if (!AVATAR_ICON.test(icon)) return { ok: false, error: "头像图标不合法" };
      else updated.avatarIcon = icon;
    }
    if (input.avatarColor !== undefined) {
      const color = input.avatarColor.trim().toLowerCase();
      if (color.length === 0) delete updated.avatarColor;
      else if (!AVATAR_COLOR.test(color)) return { ok: false, error: "头像颜色须为 #rrggbb" };
      else updated.avatarColor = color;
    }
    try {
      await store.putWorkspace(updated);
    } catch {
      return { ok: false, error: "工作区写入失败" };
    }
    return { ok: true, workspace: updated };
  }

  async function removeWorkspace(id: string): Promise<MutationResult> {
    const workspace = store.getWorkspace(id);
    if (workspace === undefined) return { ok: false, error: "工作区不存在", notFound: true };
    // 软删待清理的也一并带走：工作区移除后它们无法再恢复
    for (const conversation of [...store.listConversations(), ...store.listDeletedConversations()]) {
      if (conversation.workspaceId === id) await deleteConversation(conversation.id);
    }
    try {
      await store.removeWorkspace(id);
    } catch {
      return { ok: false, error: "工作区删除失败" };
    }
    return { ok: true };
  }

  function memoryTarget(id: string): WorkspaceRecord {
    const workspace = store.getWorkspace(id);
    if (workspace === undefined) throw new WorkspaceMemoryError(404, "工作区不存在");
    return workspace;
  }

  function readWorkspaceMemory(id: string): WorkspaceMemoryView {
    return readMemory(memoryTarget(id).path);
  }

  function writeWorkspaceMemory(id: string, content: string): WorkspaceMemoryView {
    return writeMemory(memoryTarget(id).path, content);
  }

  return { listWorkspaces, addWorkspace, updateWorkspace, removeWorkspace, readWorkspaceMemory, writeWorkspaceMemory };
}
