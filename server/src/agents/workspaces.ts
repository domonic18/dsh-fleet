import { normalizeWorkspacePath, workspaceId, workspaceName } from "./store-records.js";
import type { AgentsStore, MutationResult, WorkspaceRecord, WorkspaceResult } from "./types.js";

export interface WorkspaceCrudDeps {
  store: AgentsStore;
  iso(): string;
  deleteConversation(conversationId: string): Promise<MutationResult>;
}

export interface WorkspaceCrud {
  listWorkspaces(): WorkspaceRecord[];
  addWorkspace(inputPath: string): Promise<WorkspaceResult>;
  removeWorkspace(id: string): Promise<MutationResult>;
}

export function createWorkspaceCrud(deps: WorkspaceCrudDeps): WorkspaceCrud {
  const { store, iso, deleteConversation } = deps;

  function listWorkspaces(): WorkspaceRecord[] {
    return store.listWorkspaces().sort((a, b) => a.addedAt.localeCompare(b.addedAt));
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

  async function removeWorkspace(id: string): Promise<MutationResult> {
    const workspace = store.getWorkspace(id);
    if (workspace === undefined) return { ok: false, error: "工作区不存在", notFound: true };
    for (const conversation of store.listConversations()) {
      if (conversation.workspaceId === id) await deleteConversation(conversation.id);
    }
    try {
      await store.removeWorkspace(id);
    } catch {
      return { ok: false, error: "工作区删除失败" };
    }
    return { ok: true };
  }

  return { listWorkspaces, addWorkspace, removeWorkspace };
}
