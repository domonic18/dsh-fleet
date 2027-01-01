import type { PromptRequest } from "../agents/attachments.js";
import type { AgentsManager } from "../agents/manager.js";
import type { ConversationSnapshot } from "../agents/timeline.js";
import type {
  BroadcastListener,
  ConfigureConversationInput,
  ConversationRecord,
  ConversationResult,
  ItemPatch,
  MutationResult,
} from "../agents/types.js";

// 引擎对「一个可被 IM 驱动的对话宿主」的最小要求。v1 只有本机 AgentsManager；
// 远程设备对话要等 devices 通道抽象出统一接口后再加实现
export interface TurnHost {
  conversation(conversationId: string): ConversationRecord | undefined;
  prompt(conversationId: string, input: PromptRequest): Promise<MutationResult>;
  cancel(conversationId: string): MutationResult;
  respond(conversationId: string, requestId: string, decision: Record<string, unknown>): MutationResult;
  annotate(conversationId: string, itemId: string, patch: ItemPatch): MutationResult;
  configure(conversationId: string, input: ConfigureConversationInput): Promise<ConversationResult>;
  snapshot(conversationId: string): ConversationSnapshot | undefined;
  subscribe(conversationId: string, listener: BroadcastListener): () => void;
}

export function createLocalTurnHost(manager: AgentsManager): TurnHost {
  return {
    conversation: (conversationId) => manager.listConversations().find((record) => record.id === conversationId),
    prompt: (conversationId, input) => manager.prompt(conversationId, input),
    cancel: (conversationId) => manager.cancel(conversationId),
    respond: (conversationId, requestId, decision) => manager.respond(conversationId, requestId, decision),
    annotate: (conversationId, itemId, patch) => manager.annotateItem(conversationId, itemId, patch),
    configure: (conversationId, input) => manager.configureConversation(conversationId, input),
    snapshot: (conversationId) => manager.snapshot(conversationId),
    subscribe: (conversationId, listener) => manager.subscribe(conversationId, listener),
  };
}
