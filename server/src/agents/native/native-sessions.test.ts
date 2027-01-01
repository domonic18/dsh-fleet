import { appendFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { createEventLog } from "../event-log.js";
import { memoryTable } from "../memory-table-fixture.js";
import { createAgentsStore } from "../store.js";
import type { AgentsStore, ConversationRecord, TranscriptRecord, WorkspaceRecord } from "../types.js";
import { createNativeSessionService } from "./native-sessions.js";

const SID = "11111111-1111-4111-8111-111111111111";
const AT1 = "2026-12-20T10:00:00.000Z";
const AT2 = "2026-12-21T10:00:00.000Z";
const dirs: string[] = [];

afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

let workspaceCwd = "";
function turn(prefix: string, userText: string, reply: string, timestamp: string): string {
  return (
    `${JSON.stringify({ type: "user", uuid: `${prefix}-u`, timestamp, cwd: workspaceCwd, message: { content: userText } })}\n` +
    `${JSON.stringify({ type: "assistant", uuid: `${prefix}-a`, timestamp, cwd: workspaceCwd, message: { content: [{ type: "text", text: reply }] } })}\n`
  );
}

interface Env {
  store: AgentsStore;
  service: ReturnType<typeof createNativeSessionService>;
  file: string;
  tables: ReturnType<typeof makeTables>;
}

function makeTables() {
  return { workspaces: memoryTable<WorkspaceRecord>(), conversations: memoryTable<ConversationRecord>(), transcript: memoryTable<TranscriptRecord>() };
}

async function setup(): Promise<Env> {
  const root = mkdtempSync(join(tmpdir(), "native-svc-"));
  dirs.push(root);
  const workspaceDir = join(root, "ws");
  workspaceCwd = workspaceDir;
  const claudeConfig = join(root, "cfg");
  mkdirSync(workspaceDir, { recursive: true });
  const bucket = join(claudeConfig, "projects", workspaceDir.replace(/[^a-zA-Z0-9]/g, "-"));
  mkdirSync(bucket, { recursive: true });
  const file = join(bucket, `${SID}.jsonl`);
  writeFileSync(file, `${JSON.stringify({ type: "custom-title", customTitle: "测试原生会话" })}\n${turn("p1", "第一问", "第一答", AT1)}`);
  const tables = makeTables();
  const store = createAgentsStore(tables);
  await store.putWorkspace({ id: "a".repeat(64), path: workspaceDir, name: "ws", addedAt: AT1 });
  const log = createEventLog({ store, iso: () => new Date().toISOString() });
  let seqId = 0;
  const service = createNativeSessionService({
    store,
    log,
    resolveAgent: () => undefined,
    iso: () => "2027-01-01T00:00:00.000Z",
    newId: () => `native-conv-${String(++seqId)}`,
    env: { CLAUDE_CONFIG_DIR: claudeConfig },
    home: join(root, "empty-home"),
  });
  return { store, service, file, tables };
}

describe("native-sessions 严格导入与并发安全", () => {
  it("同 sessionId 并发 import 走单飞：返回同一对话、事件不重复", async () => {
    const env = await setup();
    const [a, b] = await Promise.all([
      env.service.importSession({ workspaceId: "a".repeat(64), sessionId: SID }),
      env.service.importSession({ workspaceId: "a".repeat(64), sessionId: SID }),
    ]);
    expect(a.ok && b.ok).toBe(true);
    if (a.ok && b.ok) {
      expect(a.conversation.id).toBe(b.conversation.id);
      const linked = env.store.listConversations().filter((c) => c.agentSessionRef === SID);
      expect(linked).toHaveLength(1);
      const users = env.store.listEvents(a.conversation.id).filter((r) => r.event.type === "user-message");
      expect(users).toHaveLength(1);
    }
    env.service.dispose();
  });

  it("初始导入中途写盘失败：全或无回滚，不建对话记录、不留半截事件", async () => {
    const env = await setup();
    let calls = 0;
    const origPut = env.tables.transcript.put;
    env.tables.transcript.put = async (key, value) => {
      calls += 1;
      if (calls === 3) throw new Error("模拟磁盘写失败");
      return origPut(key, value);
    };
    await expect(env.service.importSession({ workspaceId: "a".repeat(64), sessionId: SID })).rejects.toThrow("模拟磁盘写失败");
    expect(env.store.listConversations()).toEqual([]);
    expect(env.tables.transcript.map.size).toBe(0);
    env.service.dispose();
  });

  it("增量 sync 写失败：回滚本批新事件且不推进 offset，修复存储后重试不漏不重", async () => {
    const env = await setup();
    const imported = await env.service.importSession({ workspaceId: "a".repeat(64), sessionId: SID });
    if (!imported.ok) throw new Error(imported.error);
    const id = imported.conversation.id;
    const baseCount = env.store.listEvents(id).length;
    const beforeOffset = env.store.getConversation(id)!.nativeSource!.offset;
    appendFileSync(env.file, turn("p2", "增量第二问", "增量第二答", AT2));

    const origPut = env.tables.transcript.put;
    let fail = true;
    env.tables.transcript.put = async (key, value) => {
      if (fail && key.startsWith(`${id}/`) && Number(key.slice(key.lastIndexOf("/") + 1)) > baseCount) {
        fail = false;
        throw new Error("增量写失败");
      }
      return origPut(key, value);
    };
    await expect(env.service.sync(id)).rejects.toThrow("增量写失败");
    env.tables.transcript.put = origPut;
    expect(env.store.listEvents(id)).toHaveLength(baseCount);
    expect(env.store.getConversation(id)!.nativeSource!.offset).toBe(beforeOffset);

    // 存储恢复后重试：完整同步一次且不重复
    await env.service.sync(id);
    await env.service.sync(id);
    const events = env.store.listEvents(id);
    const texts = events.filter((r) => r.event.type === "user-message").map((r) => (r.event as { text: string }).text);
    expect(texts).toEqual(["第一问", "增量第二问"]);
    env.service.dispose();
  });

  it("并发触发多次 sync 同一外部增量只导入一次；水位不被旧快照回退", async () => {
    const env = await setup();
    const imported = await env.service.importSession({ workspaceId: "a".repeat(64), sessionId: SID });
    if (!imported.ok) throw new Error(imported.error);
    appendFileSync(env.file, turn("p2", "外部追问", "外部回答", AT2));
    await Promise.all([env.service.sync(imported.conversation.id), env.service.sync(imported.conversation.id)]);
    const users = env.store.listEvents(imported.conversation.id).filter((r) => r.event.type === "user-message").map((r) => (r.event as { text: string }).text);
    expect(users).toEqual(["第一问", "外部追问"]);
    env.service.dispose();
  });
});
