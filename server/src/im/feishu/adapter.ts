import { createFeishuClient, fetchBotName } from "./client.js";
import type { FeishuClient } from "./client.js";
import { createLarkCli } from "./cli.js";
import type { LarkCli } from "./cli.js";
import { createEventConsumer } from "./events.js";
import type { ConsumerState, EventConsumer } from "./events.js";
import { ensureProfile, removeProfile } from "./profile.js";
import { beginRegistration, BOT_NAME, pollRegistration, switchToLark } from "./register.js";
import type { RegistrationSession } from "./register.js";
import { renderPrompt } from "./render.js";
import { clearState, readState, writeState } from "./state.js";
import type { FeishuState } from "./state.js";
import type { ChannelStateView, ImAdapter, InboundMessage } from "../types.js";

const MAX_TEXT_BYTES = 24 * 1024;

export type RegisterOutcome =
  | { status: "pending"; intervalSec: number }
  | { status: "expired" }
  | { status: "denied"; message: string }
  | { status: "error"; message: string }
  | { status: "completed"; appId: string; botName: string; ownerName?: string; tenantName?: string };

export interface RegisterBeginView {
  verificationUrl: string;
  expiresAt: number;
  intervalSec: number;
}

export interface FeishuAdapter extends ImAdapter {
  beginRegister(): Promise<RegisterBeginView>;
  pollRegister(): Promise<RegisterOutcome>;
  disconnect(): Promise<void>;
}

export interface FeishuAdapterOptions {
  dir: string;
  cli?: LarkCli;
  fetch?: typeof globalThis.fetch;
  now?(): number;
  warn?(text: string): void;
  // 消费进程存活多久算 online；单测给很小值
  onlineAfterMs?: number;
}

// 薄适配器：扫码创建、profile、事件消费、出站收发。密钥只在 register → lark-cli profile 之间过手，
// 既不进状态文件也不进返回值；设备码留在服务端，轮询接口不需要客户端回传
export function createFeishuAdapter(options: FeishuAdapterOptions): FeishuAdapter {
  const cli = options.cli ?? createLarkCli();
  const warn = options.warn ?? ((): void => {});
  let state: FeishuState | undefined = readState(options.dir, warn);
  let registerSession: RegistrationSession | undefined;
  let consumer: EventConsumer | undefined;
  let inbound: ((message: InboundMessage) => void) | undefined;
  let consumerState: { state: ConsumerState; detail?: string } = { state: "connecting" };

  // exactOptionalPropertyTypes：未注入的项整个省略，不往接口里塞 undefined
  const registerOptions = {
    ...(options.fetch === undefined ? {} : { fetch: options.fetch }),
    ...(options.now === undefined ? {} : { now: options.now }),
  };

  function client(): FeishuClient {
    const current = state;
    if (current === undefined) throw new Error("飞书通道尚未连接");
    return createFeishuClient(cli, current.profileName);
  }

  function startConsumer(): void {
    const current = state;
    if (current === undefined || inbound === undefined) return;
    consumer = createEventConsumer({
      cli,
      profile: current.profileName,
      appId: current.appId,
      onMessage: (message) => {
        // 只有所有者能进来：发送者名直接认状态里扫码人的名字，省掉一次查用户接口
        if (current.ownerName !== undefined && message.senderId === current.ownerOpenId) message.senderName = current.ownerName;
        inbound?.(message);
      },
      onState: (next, detail) => {
        consumerState = { state: next, ...(detail === undefined ? {} : { detail }) };
      },
      warn,
      ...(options.onlineAfterMs === undefined ? {} : { onlineAfterMs: options.onlineAfterMs }),
    });
    consumer.start();
  }

  const adapter: FeishuAdapter = {
    id: "feishu",
    label: "飞书",
    capabilities: { editMessage: true, maxTextBytes: MAX_TEXT_BYTES, group: false },
    status(): ChannelStateView {
      const current = state;
      if (current === undefined) return { state: "unconfigured" };
      return {
        state: consumerState.state,
        ...(consumerState.detail === undefined ? {} : { detail: consumerState.detail }),
        ownerId: current.ownerOpenId,
        ...(current.ownerName === undefined ? {} : { ownerName: current.ownerName }),
        botName: current.botName,
      };
    },
    async start(onInbound) {
      inbound = onInbound;
      startConsumer();
    },
    async stop() {
      await consumer?.stop();
      consumer = undefined;
      inbound = undefined;
      consumerState = { state: "connecting" };
    },
    async postStatus(chatId, text) {
      const messageId = await client().sendCard(chatId, text);
      return {
        update: (next) => client().updateCard(messageId, next),
        close: (finalText) => client().updateCard(messageId, finalText),
      };
    },
    async postAnswer(chatId, text) {
      await client().sendText(chatId, text);
    },
    async postPrompt(chatId, prompt) {
      await client().sendText(chatId, renderPrompt(prompt));
    },
    async postNotice(chatId, text) {
      await client().sendText(chatId, text);
    },
    async beginRegister() {
      const session = await beginRegistration(registerOptions);
      registerSession = session;
      return { verificationUrl: session.verificationUrl, expiresAt: session.expiresAt, intervalSec: session.intervalSec };
    },
    async pollRegister(): Promise<RegisterOutcome> {
      const session = registerSession;
      if (session === undefined) return { status: "error", message: "没有进行中的扫码注册，请先开始" };
      const outcome = await pollRegistration(session, registerOptions);
      if (outcome.status === "pending") {
        if (outcome.switchToLark === true) registerSession = switchToLark(session);
        return { status: "pending", intervalSec: outcome.intervalSec };
      }
      registerSession = undefined;
      if (outcome.status !== "completed") return outcome;
      try {
        const profileName = await ensureProfile(cli, { appId: outcome.appId, appSecret: outcome.appSecret, brand: outcome.brand });
      const botName = (await fetchBotName(cli, profileName)) ?? BOT_NAME;
        const next: FeishuState = {
          appId: outcome.appId,
          profileName,
          brand: outcome.brand,
          ownerOpenId: outcome.ownerOpenId ?? "",
          botName,
          createdAt: new Date(options.now?.() ?? Date.now()).toISOString(),
          ...(outcome.ownerName === undefined ? {} : { ownerName: outcome.ownerName }),
          ...(outcome.tenantName === undefined ? {} : { tenantName: outcome.tenantName }),
        };
        if (next.ownerOpenId.length === 0) return { status: "error", message: "扫码结果缺少所有者 open_id" };
        writeState(options.dir, next);
        state = next;
        startConsumer();
        return {
          status: "completed",
          appId: next.appId,
          botName: next.botName,
          ...(next.ownerName === undefined ? {} : { ownerName: next.ownerName }),
          ...(next.tenantName === undefined ? {} : { tenantName: next.tenantName }),
        };
      } catch (error) {
        return { status: "error", message: error instanceof Error ? error.message : String(error) };
      }
    },
    async disconnect() {
      registerSession = undefined;
      const current = state;
      await adapter.stop();
      if (current === undefined) return;
      await removeProfile(cli, current.profileName);
      clearState(options.dir);
      state = undefined;
    },
  };
  return adapter;
}
