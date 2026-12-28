import type { AgentsStore, ConversationRecord, Table, TranscriptRecord, WorkspaceRecord } from "./types.js";
import { conversationProblems, transcriptKey, transcriptProblems, workspaceProblems } from "./store-records.js";

function assertProblems<T>(record: T, problems: string[], label: string): T {
  if (problems.length > 0) throw new Error(`${label}不合法：${problems.join("; ")}`);
  return record;
}

function all<T>(table: Table<T>): T[] {
  const values: T[] = [];
  for (const key of table.keys()) {
    const value = table.get(key);
    if (value !== undefined) values.push(value);
  }
  return values;
}

export function createAgentsStore(tables: {
  workspaces: Table<WorkspaceRecord>;
  conversations: Table<ConversationRecord>;
  transcript: Table<TranscriptRecord>;
}): AgentsStore {
  function listWorkspaces(): WorkspaceRecord[] {
    return all(tables.workspaces);
  }

  function getWorkspace(id: string): WorkspaceRecord | undefined {
    return tables.workspaces.get(id);
  }

  function findWorkspaceByPath(path: string): WorkspaceRecord | undefined {
    return all(tables.workspaces).find((record) => record.path === path);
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
    return all(tables.conversations).filter((record) => record.deletedAt === undefined);
  }

  function listDeletedConversations(): ConversationRecord[] {
    return all(tables.conversations).filter((record) => record.deletedAt !== undefined);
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

  function listEvents(conversationId: string): TranscriptRecord[] {
    return all(tables.transcript)
      .filter((record) => record.conversationId === conversationId)
      .sort((a, b) => a.seq - b.seq);
  }

  async function appendEvent(record: TranscriptRecord): Promise<void> {
    assertProblems(record, transcriptProblems(record), "事件记录");
    await tables.transcript.put(transcriptKey(record.conversationId, record.seq), record);
  }

  async function removeEvents(conversationId: string): Promise<void> {
    const keys: string[] = [];
    for (const key of tables.transcript.keys()) {
      const record = tables.transcript.get(key);
      if (record?.conversationId === conversationId) keys.push(key);
    }
    if (keys.length > 0) await tables.transcript.deleteMany(keys);
  }

  function nextSeq(conversationId: string): number {
    let max = 0;
    for (const record of all(tables.transcript)) {
      if (record.conversationId === conversationId && record.seq > max) max = record.seq;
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
    nextSeq,
  };
}
