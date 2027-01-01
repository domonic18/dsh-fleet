import type { ConversationRecord } from "./conversation.js";
import type { TranscriptRecord } from "./transcript.js";
import type { WorkspaceRecord } from "./workspace.js";

export interface Table<T> {
  get(key: string): T | undefined;
  // prefix 按最后一个 / 切成目录前缀 + 键名前缀（转录键是 <conversationId>/<seq>）：只读前缀所在的目录，
  // 不扫整表；prefix 为空 = 顶层（无嵌套的表即全量）
  keys(prefix?: string): string[];
  list(prefix: string): T[];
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
  removeEvent(conversationId: string, seq: number): Promise<void>;
  nextSeq(conversationId: string): number;
}
