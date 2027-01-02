import { describe, expect, it } from "vitest";
import { createEventLog } from "../event-log.js";
import { memoryTable } from "../memory-table-fixture.js";
import { createAgentsStore } from "../store.js";
import type { ConversationRecord, TranscriptRecord, WorkspaceRecord } from "../types.js";
import { createNativeSessionService } from "./native-sessions.js";
import type { NativeSourceProvider } from "./provider.js";

const WS_ID = "a".repeat(64);

function fakeProvider(): NativeSourceProvider {
  let extra = 0;
  return {
    agentKind: "codex",
    label: "FakeCodex",
    isValidSessionId: (id) => id.startsWith("sess-"),
    isAllowedPath: (p) => p.startsWith("/fake-native/"),
    scan: () => Promise.resolve([{ sessionId: "sess-1", title: "T1", preview: "p", updatedAt: "2027-01-01T00:00:00.000Z" }]),
    locate: (_ws, sid) => `/fake-native/${sid}.jsonl`,
    advanceOwnTurnOffset: (meta) => (extra > meta.offset ? { ...meta, offset: extra } : undefined),
    readInitial: ({ path }) =>
      Promise.resolve({
        events: [{ at: "2027-01-01T00:00:00.000Z", event: { type: "user-message", text: "初始" } }],
        title: "初始标题",
        createdAt: "2027-01-01T00:00:00.000Z",
        updatedAt: "2027-01-01T00:00:00.000Z",
        nextMeta: { path, offset: 10, uuids: [], openTurn: false, openTools: [] },
      }),
    readDelta: (meta) => {
      extra += 1;
      const off = 10 + extra;
      return Promise.resolve({
        events: [{ at: "2027-01-02T00:00:00.000Z", event: { type: "user-message", text: `增量${String(extra)}` } }],
        nextMeta: { ...meta, offset: off },
        lastEventAt: "2027-01-02T00:00:00.000Z",
      });
    },
  };
}

describe("NativeSourceProvider 插件契约", () => {
  it("非 Claude 类型 provider 走同一套导入、增量同步与水位编排", async () => {
    const store = createAgentsStore({
      workspaces: memoryTable<WorkspaceRecord>(),
      conversations: memoryTable<ConversationRecord>(),
      transcript: memoryTable<TranscriptRecord>(),
    });
    await store.putWorkspace({ id: WS_ID, path: "/ws", name: "ws", addedAt: "2027-01-01T00:00:00.000Z" });
    const log = createEventLog({ store, iso: () => "2027-01-02T00:00:00.000Z" });
    let idSeq = 0;
    const service = createNativeSessionService({
      store,
      log,
      resolveAgent: () => undefined,
      iso: () => "2027-01-02T00:00:00.000Z",
      newId: () => `conv-${String(++idSeq)}`,
      provider: fakeProvider(),
    });

    expect((await service.list(WS_ID)).map((s) => s.sessionId)).toEqual(["sess-1"]);
    const imported = await service.importSession({ workspaceId: WS_ID, sessionId: "sess-1" });
    if (!imported.ok) throw new Error(imported.error);
    expect(imported.conversation.kind).toBe("codex");
    expect(imported.conversation.nativeSource?.offset).toBe(10);
    // 再次导入去重并触发 sync 拉到增量
    await service.importSession({ workspaceId: WS_ID, sessionId: "sess-1" });
    const after = store.getConversation(imported.conversation.id);
    expect(after?.nativeSource?.offset).toBeGreaterThan(10);
    service.dispose();
  });
});
