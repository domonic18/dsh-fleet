import { mkdtempSync, realpathSync, rmSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import type { AgentsManager } from "./manager.js";
import { createAgentsState } from "./service.js";
import type { WorkspaceRecord } from "./types.js";

const roots: string[] = [];

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

function manager(workspaces: WorkspaceRecord[]): Pick<AgentsManager, "listWorkspaces" | "listConversations" | "pendingRequests"> {
  return { listWorkspaces: () => workspaces, listConversations: () => [], pendingRequests: () => ({}) };
}

function workspace(path: string): WorkspaceRecord {
  return { id: "w1", path, name: "ws", addedAt: "2026-12-31T00:00:00.000Z" };
}

describe("createAgentsState", () => {
  it("aggregates workspaces with realPath, conversations, pending requests, catalog, home and dataDir", async () => {
    const root = mkdtempSync(join(tmpdir(), "fleet-state-"));
    roots.push(root);
    const state = await createAgentsState({ manager: manager([workspace(root)]), catalog: async () => [], dataDir: "/data" });
    expect(state.workspaces).toEqual([{ ...workspace(root), realPath: realpathSync(root) }]);
    expect(state).toMatchObject({ conversations: [], pendingRequests: {}, catalog: [], home: homedir(), dataDir: "/data" });
  });

  it("omits realPath for a directory that no longer exists", async () => {
    const root = mkdtempSync(join(tmpdir(), "fleet-state-"));
    roots.push(root);
    const gone = join(root, "gone");
    const state = await createAgentsState({ manager: manager([workspace(gone)]), catalog: async () => [], dataDir: "/data" });
    expect(state.workspaces).toEqual([workspace(gone)]);
  });
});
