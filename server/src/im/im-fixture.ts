import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setup, settle, workspaceAndConversation } from "../agents/manager-fixture.js";
import type { SetupCtx } from "../agents/manager-fixture.js";
import type { TranscriptEvent } from "../agents/types.js";
import { createImService } from "./service.js";
import type { ImService } from "./service.js";
import type { ChannelState, ImAdapter, ImCapabilities, InboundMessage, PromptView } from "./types.js";

export const OWNER = "ou_owner";
export const CHAT = "oc_chat";

export interface FakeStatus {
  text: string;
  updates: string[];
  closed: string | undefined;
}

export interface FakeAdapter extends ImAdapter {
  capabilities: ImCapabilities;
  notices: string[];
  answers: string[];
  prompts: PromptView[];
  statuses: FakeStatus[];
  ownerId: string | undefined;
  state: ChannelState;
  started: boolean;
  emit(text: string, overrides?: Partial<InboundMessage>): void;
}

export function fakeAdapter(): FakeAdapter {
  let inbound: ((message: InboundMessage) => void) | undefined;
  let counter = 0;
  const adapter: FakeAdapter = {
    id: "fake",
    label: "Fake IM",
    capabilities: { editMessage: true, maxTextBytes: 24 * 1024, group: false },
    ownerId: OWNER,
    state: "online",
    started: false,
    notices: [],
    answers: [],
    prompts: [],
    statuses: [],
    status: () => ({ state: adapter.state, ...(adapter.ownerId === undefined ? {} : { ownerId: adapter.ownerId }) }),
    start: async (onInbound) => {
      inbound = onInbound;
      adapter.started = true;
    },
    stop: async () => {
      inbound = undefined;
      adapter.started = false;
    },
    postStatus: async (_chatId, text) => {
      const record: FakeStatus = { text, updates: [], closed: undefined };
      adapter.statuses.push(record);
      return {
        update: async (next) => {
          record.updates.push(next);
        },
        close: async (final) => {
          record.closed = final;
        },
      };
    },
    postAnswer: async (_chatId, text) => {
      adapter.answers.push(text);
    },
    postPrompt: async (_chatId, prompt) => {
      adapter.prompts.push(prompt);
    },
    postNotice: async (_chatId, text) => {
      adapter.notices.push(text);
    },
    emit(text, overrides = {}) {
      counter += 1;
      inbound?.({ chatId: CHAT, chatType: "p2p", senderId: OWNER, messageId: `m-${String(counter)}`, text, ...overrides });
    },
  };
  return adapter;
}



export interface ImFixture {
  ctx: SetupCtx;
  adapter: FakeAdapter;
  readonly service: ImService;
  conversationId: string;
  // 让当前回合的假驱动发一条协议事件
  emit(event: TranscriptEvent): void;
  pair(): Promise<void>;
  // 先排空 IM 入站串行链，再让出几轮宏任务给发件箱泵与驱动异步事件落库
  flush(): Promise<void>;
  // 直接改落库记录：绕开配置校验，模拟「绑定之后用户在别处把权限改掉了」
  setPermissionMode(mode: string): Promise<void>;
  // 停掉 IM 服务再按同一状态目录起一遍（模拟重启）
  restart(): Promise<void>;
}

export async function setupIm(): Promise<ImFixture> {
  const ctx = setup();
  const { conversation } = await workspaceAndConversation(ctx);
  const adapter = fakeAdapter();
  const dataDir = join(mkdtempSync(join(tmpdir(), "fleet-im-")), "agents");
  let service = createImService({ agents: { manager: ctx.manager, dataDir }, adapters: [adapter] });
  await service.start();
  return {
    ctx,
    adapter,
    get service() {
      return service;
    },
    conversationId: conversation.id,
    async flush() {
      await service.idle();
      for (let index = 0; index < 4; index += 1) await settle();
    },
    async setPermissionMode(mode) {
      const record = ctx.store.getConversation(conversation.id);
      if (record === undefined) throw new Error("对话不存在");
      await ctx.tables.conversations.put(conversation.id, { ...record, permissionMode: mode });
    },
    async restart() {
      await service.dispose();
      service = createImService({ agents: { manager: ctx.manager, dataDir }, adapters: [adapter] });
      await service.start();
    },
    emit(event) {
      const call = ctx.calls.at(-1);
      if (call === undefined) throw new Error("还没有回合");
      call.hooks.emit(event);
    },
    async pair() {
      const ticket = await service.beginPair(adapter.id, conversation.id);
      if (!ticket.ok) throw new Error(`配对失败：${ticket.error}`);
      adapter.emit(`pair ${ticket.code}`);
      await service.idle();
      for (let index = 0; index < 4; index += 1) await settle();
    },
  };
}
