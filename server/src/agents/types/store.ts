import type { ConversationRecord } from "./conversation.js";
import type { TranscriptRecord } from "./transcript.js";
import type { WorkspaceRecord } from "./workspace.js";

export interface Table<T> {
  get(key: string): T | undefined;
  keys(): string[];
  put(key: string, value: T): Promise<void>;
  delete(key: string): Promise<void>;
  deleteMany(keys: string[]): Promise<void>;
}

export interface AgentsStore {
  listWorkspaces(): WorkspaceRecord[];
  getWorkspace(id: string): WorkspaceRecord | undefined;
  findWorkspaceByPath(path: string): WorkspaceRecord | undefined;
  putWorkspace(record: WorkspaceRecord): Promise<void>;
  removeWorkspace(id: string): Promise<void>;
  // 软删（deletedAt）的对话不在 listConversations / getConversation 里，只能经 listDeletedConversations 找到
  listConversations(): ConversationRecord[];
  listDeletedConversations(): ConversationRecord[];
  getConversation(id: string): ConversationRecord | undefined;
  putConversation(record: ConversationRecord): Promise<void>;
  removeConversation(id: string): Promise<void>;
  listEvents(conversationId: string): TranscriptRecord[];
  appendEvent(record: TranscriptRecord): Promise<void>;
  removeEvents(conversationId: string): Promise<void>;
  nextSeq(conversationId: string): number;
}
