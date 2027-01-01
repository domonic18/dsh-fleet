import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { workspaceId } from "./store-records.js";
import { createAgentsStoreFs, createFsTable } from "./store-fs.js";
import type { ConversationRecord, TranscriptRecord, WorkspaceRecord } from "./types.js";

const AT = "2026-12-27T00:00:00.000Z";
const roots: string[] = [];

interface Thing {
  id: string;
  n: number;
}

function tmpRoot(): string {
  const root = mkdtempSync(join(tmpdir(), "agents-store-"));
  roots.push(root);
  return root;
}

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

describe("createFsTable", () => {
  it("round-trips records through disk and reopens cold", async () => {
    const root = tmpRoot();
    const first = createFsTable<Thing>({ dir: join(root, "widgets") });
    await first.put("a", { id: "a", n: 1 });
    const second = createFsTable<Thing>({ dir: join(root, "widgets") });
    expect(second.get("a")).toEqual({ id: "a", n: 1 });
    expect(second.get("missing")).toBeUndefined();
    expect(readFileSync(join(root, "widgets", "a.json"), "utf8")).toBe(JSON.stringify({ id: "a", n: 1 }));
  });

  it("stores nested keys as directories and lists them sorted", async () => {
    const root = tmpRoot();
    const table = createFsTable<Thing>({ dir: join(root, "transcript") });
    await table.put("conv-2/0000000001", { id: "b1", n: 1 });
    await table.put("conv-1/0000000002", { id: "a2", n: 2 });
    await table.put("conv-1/0000000001", { id: "a1", n: 1 });
    expect(existsSync(join(root, "transcript", "conv-1", "0000000002.json"))).toBe(true);
    expect(table.keys()).toEqual(["conv-1/0000000001", "conv-1/0000000002", "conv-2/0000000001"]);
    expect(table.get("conv-2/0000000001")).toEqual({ id: "b1", n: 1 });
  });

  it("reads one conversation's records by key prefix, sorted, without touching other directories", async () => {
    const root = tmpRoot();
    const table = createFsTable<Thing>({ dir: join(root, "transcript") });
    await table.put("conv-1/0000000002", { id: "a2", n: 2 });
    await table.put("conv-1/0000000001", { id: "a1", n: 1 });
    await table.put("conv-2/0000000001", { id: "b1", n: 1 });
    await table.put("top", { id: "t", n: 0 });
    expect(table.keys("conv-1/")).toEqual(["conv-1/0000000001", "conv-1/0000000002"]);
    expect(table.list("conv-1/")).toEqual([
      { id: "a1", n: 1 },
      { id: "a2", n: 2 },
    ]);
    expect(table.list("conv-3/")).toEqual([]);
    expect(table.list("")).toEqual([{ id: "t", n: 0 }]);
  });

  it("leaves no tmp files behind after concurrent puts", async () => {
    const root = tmpRoot();
    const table = createFsTable<Thing>({ dir: join(root, "widgets") });
    await Promise.all([table.put("a", { id: "a", n: 1 }), table.put("b", { id: "b", n: 2 })]);
    expect(readdirSync(join(root, "widgets")).sort()).toEqual(["a.json", "b.json"]);
  });

  it("quarantines corrupt records and warns instead of throwing", async () => {
    const root = tmpRoot();
    const warnings: string[] = [];
    const table = createFsTable<Thing>({ dir: join(root, "widgets"), warn: (message) => warnings.push(message) });
    mkdirSync(join(root, "widgets"), { recursive: true });
    writeFileSync(join(root, "widgets", "bad.json"), "{not json", "utf8");
    expect(table.get("bad")).toBeUndefined();
    expect(existsSync(join(root, "widgets", "bad.json.corrupt"))).toBe(true);
    expect(warnings).toEqual(["损坏记录已隔离：bad"]);
    expect(table.keys()).toEqual([]);
    await table.put("bad", { id: "bad", n: 1 });
    expect(table.get("bad")).toEqual({ id: "bad", n: 1 });
  });

  it("deletes records, prunes empty key directories and tolerates missing keys", async () => {
    const root = tmpRoot();
    const table = createFsTable<Thing>({ dir: join(root, "transcript") });
    await table.put("conv-1/0000000001", { id: "a", n: 1 });
    await table.put("conv-1/0000000002", { id: "b", n: 2 });
    await table.put("conv-2/0000000001", { id: "c", n: 3 });
    await table.delete("conv-1/0000000001");
    expect(existsSync(join(root, "transcript", "conv-1"))).toBe(true);
    await table.deleteMany(["conv-1/0000000002", "missing"]);
    expect(existsSync(join(root, "transcript", "conv-1"))).toBe(false);
    expect(table.keys()).toEqual(["conv-2/0000000001"]);
    await table.delete("missing");
    expect(existsSync(join(root, "transcript"))).toBe(true);
  });
});

describe("createAgentsStoreFs", () => {
  it("persists workspaces, conversations and events across cold restarts", async () => {
    const root = tmpRoot();
    const first = createAgentsStoreFs({ dataDir: join(root, "agents") });
    const workspace: WorkspaceRecord = { id: workspaceId("/tmp/project"), path: "/tmp/project", name: "project", addedAt: AT };
    await first.putWorkspace(workspace);
    const conversation: ConversationRecord = {
      id: "conv-1",
      workspaceId: workspace.id,
      agentId: "claude-code",
      kind: "claude-code",
      title: "",
      createdAt: AT,
      updatedAt: AT,
      status: "idle",
    };
    await first.putConversation(conversation);
    await first.appendEvent({ conversationId: "conv-1", seq: 1, at: AT, event: { type: "turn-start" } });
    await first.appendEvent({ conversationId: "conv-1", seq: 2, at: AT, event: { type: "turn-end", status: "ok" } });
    const second = createAgentsStoreFs({ dataDir: join(root, "agents") });
    expect(second.listWorkspaces()).toEqual([workspace]);
    expect(second.getConversation("conv-1")).toEqual(conversation);
    expect(second.listEvents("conv-1").map((record: TranscriptRecord) => record.seq)).toEqual([1, 2]);
    expect(second.nextSeq("conv-1")).toBe(3);
    await second.removeEvents("conv-1");
    expect(second.listEvents("conv-1")).toEqual([]);
    expect(existsSync(join(root, "agents", "transcript", "conv-1"))).toBe(false);
  });
  it("FsTable 拒绝越界目录键（../），合法对话 id 不受影响", async () => {
    const root = tmpRoot();
    const table = createFsTable<{ id: string }>({ dir: join(root, "conversations") });
    await expect(table.put("../escaped", { id: "bad" })).rejects.toThrow("越界");
    expect(table.get("../escaped")).toBeUndefined();
    await table.delete("../escaped");
    expect(existsSync(join(root, "escaped.json"))).toBe(false);
    await table.put("conv-1", { id: "conv-1" });
    expect(table.get("conv-1")).toEqual({ id: "conv-1" });
  });
});
