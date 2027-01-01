import type { AgentsStore, ConversationRecord, Table, TranscriptRecord, WorkspaceRecord } from "./types.js";
import { conversationProblems, transcriptKey, transcriptProblems, workspaceProblems } from "./store-records.js";

function assertProblems<T>(record: T, problems: string[], label: string): T {
  if (problems.length > 0) throw new Error(`${label}不合法：${problems.join("; ")}`);
  return record;
}

export function createAgentsStore(tables: {
  workspaces: Table<WorkspaceRecord>;
  conversations: Table<ConversationRecord>;
  transcript: Table<TranscriptRecord>;
}): AgentsStore {
  function listWorkspaces(): WorkspaceRecord[] {
    return tables.workspaces.list("");
  }

  function getWorkspace(id: string): WorkspaceRecord | undefined {
    return tables.workspaces.get(id);
  }

  function findWorkspaceByPath(path: string): WorkspaceRecord | undefined {
    return tables.workspaces.list("").find((record) => record.path === path);
  }

  async function putWorkspace(record: WorkspaceRecord): Promise<void> {
    assertProblems(record, workspaceProblems(record), "工作区记录");
    await tables.workspaces.put(record.id, record);
  }

  async function removeWorkspace(id: string): Promise<void> {
    await tables.workspaces.delete(id);
  }

  // 软删的对话（deletedAt）对业务层视作不存在：所有读路径都在这里过滤，不会被 prompt/applyTurnEnd 之类复活
  function listConversations(): ConversationRecord[] {
    return tables.conversations.list("").filter((record) => record.deletedAt === undefined);
  }

  function listDeletedConversations(): ConversationRecord[] {
    return tables.conversations.list("").filter((record) => record.deletedAt !== undefined);
  }

  function getConversation(id: string): ConversationRecord | undefined {
    const record = tables.conversations.get(id);
    return record !== undefined && record.deletedAt === undefined ? record : undefined;
  }

  async function putConversation(record: ConversationRecord): Promise<void> {
    assertProblems(record, conversationProblems(record), "对话记录");
    await tables.conversations.put(record.id, record);
  }

  async function removeConversation(id: string): Promise<void> {
    await tables.conversations.delete(id);
  }

  // 转录键是 <conversationId>/<seq>：按前缀只读该对话的目录，不扫整张表
  function listEvents(conversationId: string): TranscriptRecord[] {
    return tables.transcript.list(`${conversationId}/`).sort((a, b) => a.seq - b.seq);
  }

  async function appendEvent(record: TranscriptRecord): Promise<void> {
    assertProblems(record, transcriptProblems(record), "事件记录");
    await tables.transcript.put(transcriptKey(record.conversationId, record.seq), record);
  }

  async function removeEvent(conversationId: string, seq: number): Promise<void> {
    await tables.transcript.delete(transcriptKey(conversationId, seq));
  }

  async function removeEvents(conversationId: string): Promise<void> {
    const keys = tables.transcript.keys(`${conversationId}/`);
    if (keys.length > 0) await tables.transcript.deleteMany(keys);
  }

  function nextSeq(conversationId: string): number {
    let max = 0;
    for (const key of tables.transcript.keys(`${conversationId}/`)) {
      const seq = Number(key.slice(key.lastIndexOf("/") + 1));
      if (Number.isSafeInteger(seq) && seq > max) max = seq;
    }
    return max + 1;
  }

  return {
    listWorkspaces,
    getWorkspace,
    findWorkspaceByPath,
    putWorkspace,
    removeWorkspace,
    listConversations,
    listDeletedConversations,
    getConversation,
    putConversation,
    removeConversation,
    listEvents,
    appendEvent,
    removeEvents,
    removeEvent,
    nextSeq,
  };
}
