import type { AttachmentMeta, PromptInput } from "./attachments.js";

export type AgentKind = "claude-code" | "codex" | "workbuddy" | "acp";

export interface AgentEntry {
  id: string;
  kind: AgentKind;
  label: string;
  command: string;
  args: string[];
  files: string[];
  preset: boolean;
  models?: string[];
  defaultModel?: string;
  defaultPermissionMode?: string;
  defaultEffort?: string;
}

export interface CatalogItem {
  id: string;
  kind: AgentKind;
  label: string;
  available: boolean;
  installable: boolean;
  permissionModes: string[];
  efforts: string[];
  models?: string[];
  defaultModel?: string;
  defaultPermissionMode?: string;
  defaultEffort?: string;
  // `<command> --version` 探测结果；只有可用的 claude-code / codex 条目才有
  version?: string;
  // PATH 上解析到的绝对路径（available 条目才有）+ 按路径推断的安装来源（Homebrew / npm；认不出不带）
  path?: string;
  source?: string;
}

export interface AgentResult {
  ok: boolean;
  error?: string;
  notFound?: boolean;
  agent?: AgentEntry;
}

export interface AgentDirectoryListing {
  ok: true;
  agents: AgentEntry[];
  userIds: string[];
  builtinIds: string[];
}

export interface AgentModel {
  id: string;
  label?: string;
}

export interface ResolvedAgent {
  entry: AgentEntry;
  item: CatalogItem;
}

export interface WorkspaceRecord {
  id: string;
  path: string;
  name: string;
  addedAt: string;
  pinned?: boolean;
  group?: string;
  avatarIcon?: string;
  avatarColor?: string;
}

export type ConversationStatus = "idle" | "running" | "error";

export interface QueuedPrompt {
  text: string;
  attachmentIds?: string[];
}

export interface ConversationRecord {
  id: string;
  workspaceId: string;
  agentId: string;
  kind: AgentKind;
  title: string;
  createdAt: string;
  updatedAt: string;
  status: ConversationStatus;
  agentSessionRef?: string;
  model?: string;
  permissionMode?: string;
  effort?: string;
  resolvedModel?: string;
  pinned?: boolean;
  deletedAt?: string;
  // 最近一次被打开（SSE 订阅）时已达的 updatedAt；缺省 = 从未标记（升级前的旧记录不算未读）
  lastSeenAt?: string;
  // 运行中排队的后续消息：回合收尾自动续跑，取消清空，服务重启清空
  queued?: QueuedPrompt[];
  // 列表预览：最近一条消息折叠空白截断后的文本（user-message 写入用户消息，turn-end 取回合最新正文）
  preview?: string;
}

export interface ApprovalOption {
  id: string;
  label: string;
  kind: string;
}

export interface QuestionOption {
  label: string;
  description?: string;
}

export interface Question {
  id: string;
  question: string;
  header?: string;
  options?: QuestionOption[];
}

export interface Decision {
  optionId: string;
  label?: string;
}

export type QuestionAnswers = Record<string, { answers: string[] }>;

export interface DiffInfo {
  path: string;
  oldText: string;
  newText: string;
}

export interface ItemPatch {
  text?: string;
  title?: string;
  detail?: string;
  toolName?: string;
  input?: string;
  diff?: DiffInfo;
  requestId?: string;
  options?: ApprovalOption[];
  questions?: Question[];
  status?: string;
  output?: string;
  decision?: Decision;
  answers?: QuestionAnswers;
  exitCode?: number;
}

export interface UserMessageEvent {
  type: "user-message";
  text: string;
  attachments?: AttachmentMeta[];
}

export interface TurnStartEvent {
  type: "turn-start";
}

export type TurnStatus = "ok" | "error" | "cancelled";

export interface TurnUsage {
  durationMs?: number; inputTokens?: number; outputTokens?: number; cacheReadTokens?: number; cacheCreationTokens?: number; costUsd?: number;
}

export interface TurnEndEvent {
  type: "turn-end"; status: TurnStatus; error?: string; usage?: TurnUsage;
}

export interface ItemStartEvent extends ItemPatch {
  type: "item-start";
  itemId: string;
  kind: string;
}

export interface ItemUpdateEvent {
  type: "item-update";
  itemId: string;
  patch: ItemPatch;
}

export interface ItemFinalEvent {
  type: "item-final";
  itemId: string;
  patch: ItemPatch;
}

export type TranscriptEvent =
  | UserMessageEvent
  | TurnStartEvent
  | TurnEndEvent
  | ItemStartEvent
  | ItemUpdateEvent
  | ItemFinalEvent;

export interface ItemDeltaEvent {
  type: "item-delta";
  itemId: string;
  field: "text" | "input";
  delta: string;
}

export type TimelineEvent = TranscriptEvent | ItemDeltaEvent;

export interface TranscriptRecord {
  conversationId: string;
  seq: number;
  at: string;
  event: TranscriptEvent;
}

export type DeltaField = "text" | "input" | "output";

export interface MetaPatch {
  sessionRef?: string;
  model?: string;
}

export interface EventPayload {
  kind: "event";
  seq: number;
  at: string;
  event: TranscriptEvent;
}

export interface DeltaPayload {
  kind: "delta";
  itemId: string;
  field: DeltaField;
  delta: string;
}

export interface StatusPayload {
  kind: "status";
  conversation: ConversationRecord;
}

// 客户端要据以改变行为的提示才带 code（文案只给人看，不参与判定）
export type NoticeCode = "deleted";

export interface NoticePayload {
  kind: "notice";
  text: string;
  code?: NoticeCode;
}

export type BroadcastPayload = EventPayload | DeltaPayload | StatusPayload | NoticePayload;

export type BroadcastListener = (payload: BroadcastPayload) => void;

export interface ProtocolHooks {
  write(line: string): void;
  emit(event: TranscriptEvent): void;
  delta(itemId: string, field: DeltaField, delta: string): void;
  meta(patch: MetaPatch): void;
}

export interface ProtocolStartOptions {
  cwd: string;
  model?: string;
  permissionMode?: string;
  effort?: string;
  sessionRef?: string;
}

export interface RespondResult {
  ok: boolean;
  error?: string;
}

export interface Protocol {
  start(options: ProtocolStartOptions): void;
  prompt(input: PromptInput): void;
  respond(requestId: string, decision: Record<string, unknown>): RespondResult;
  cancel(): void;
  handleLine(line: string): void;
}

export interface Driver {
  protocol: Protocol;
  dispose(): void;
}

export interface DriverExitInfo {
  code: number | null;
  signal: NodeJS.Signals | null;
  error?: Error;
  stderrTail?: string;
}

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

export interface CreateConversationInput {
  workspaceId: string;
  agentId: string;
  model?: string;
  permissionMode?: string;
  effort?: string;
}

export interface WorkspaceUpdateInput {
  name?: string;
  pinned?: boolean;
  group?: string;
  avatarIcon?: string;
  avatarColor?: string;
}

export interface ConfigureConversationInput {
  model?: string;
  permissionMode?: string;
  effort?: string;
}

export interface WorkspaceResult {
  ok: boolean;
  error?: string;
  notFound?: boolean;
  existing?: boolean;
  workspace?: WorkspaceRecord;
}

// 机器人记忆 = 工作区根 AGENTS.md；claudeMd 描述 CLAUDE.md 是否引用了它
export interface WorkspaceMemoryView {
  path: string;
  exists: boolean;
  content: string;
  claudeMd: { exists: boolean; importsAgents: boolean };
}

export interface ConversationResult {
  ok: boolean;
  error?: string;
  notFound?: boolean;
  conflict?: boolean;
  conversation?: ConversationRecord;
}

export interface MutationResult {
  ok: boolean;
  error?: string;
  notFound?: boolean;
  conflict?: boolean;
  queued?: boolean;
  cleared?: number;
}
