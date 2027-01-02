import type { Result } from "../agents/types.js";
import { createAdmission, REFUSAL_TEXT } from "./admission.js";
import { chatKey } from "./bindings.js";
import type { Bindings } from "./bindings.js";
import type { Outbox } from "./outbox.js";
import { decisionFor, hasUnanswerableRequest, pendingRequests, viewOf } from "./pending.js";
import type { PendingRequest } from "./pending.js";
import { imPermissionProblem, safePermissionMode } from "./policy.js";
import { createTurnWatcher } from "./turn-watcher.js";
import type { TurnHost } from "./turn-host.js";
import type { BindingRecord, ChannelStatus, ImAdapter, InboundMessage, PairTicket } from "./types.js";
import type { TurnWatcher } from "./turn-watcher.js";

const PAIR_RE = /^pair\s+(\d{6})$/i;
const STOP_WORDS = new Set(["停止", "stop", "/stop"]);

const TEXT = {
  unsupported: "暂不支持该类型消息（目前只支持文字），请在 fleet 里发送。",
  gone: "绑定的对话已不存在或已删除，请在 fleet 里重新绑定。",
  stopIdle: "当前没有运行中的回合。",
  stopped: "已请求停止。",
  queued: "已排队，当前回合结束后执行。",
  notAnswer: "有一条待处理的请求，请按提示回复编号；或发送「停止」结束回合。",
  unanswerable: "Agent 有一条这里答不了的请求（多个问题），请到 fleet 里处理；或发送「停止」结束回合。",
  resolvedElsewhere: "该请求已在 fleet 里处理。",
};

export interface BindingView extends BindingRecord {
  title: string;
  missing: boolean;
}

export interface ImEngineDeps {
  host: TurnHost;
  bindings: Bindings;
  outbox: Outbox;
  adapters: readonly ImAdapter[];
  now(): number;
  warn?(message: string): void;
}

export interface ImEngine {
  start(): Promise<void>;
  // 等待当前已入队的入站链任务全部落地（测试与停机排空用；链内不可调防自等）
  idle(): Promise<void>;
  dispose(): Promise<void>;
  channels(): ChannelStatus[];
  listBindings(): BindingView[];
  beginPair(channel: string, conversationId: string): Promise<Result<PairTicket>>;
  unbind(channel: string, conversationId: string): Promise<boolean>;
}

// 通道无关的入站处理：准入 → 配对 → 命令 → 待应答请求 → 发指令。
// IM 只把消息发进已绑定的对话，从不新建对话、从不提权
export function createImEngine(deps: ImEngineDeps): ImEngine {
  const { host, bindings, outbox, adapters } = deps;
  const admission = createAdmission({ now: deps.now });
  const watchers = new Map<string, TurnWatcher>();
  const chains = new Map<string, Promise<void>>();

  function report(error: unknown): void {
    deps.warn?.(`IM 通道处理失败：${error instanceof Error ? error.message : String(error)}`);
  }

  function reply(adapter: ImAdapter, chatId: string, text: string): Promise<void> {
    return adapter.postNotice(chatId, text).catch(report);
  }

  function dropWatcher(key: string, reason?: string): void {
    watchers.get(key)?.dispose(reason);
    watchers.delete(key);
  }

  function ensureWatcher(binding: BindingRecord): void {
    const key = chatKey(binding.channel, binding.chatId);
    const adapter = adapters.find((candidate) => candidate.id === binding.channel);
    if (adapter === undefined) return;
    // 同一私聊改绑到别的对话：旧对话的观察者让位
    dropWatcher(key, "已改绑到其它对话");
    watchers.set(
      key,
      createTurnWatcher({
        adapter,
        host,
        outbox,
        chatId: binding.chatId,
        conversationId: binding.conversationId,
        now: deps.now,
        ...(deps.warn === undefined ? {} : { warn: deps.warn }),
        onGone: () => {
          dropWatcher(key, "对话已删除");
          void bindings.removeByChat(binding.channel, binding.chatId).catch(report);
        },
      }),
    );
  }

  async function pairCommand(adapter: ImAdapter, message: InboundMessage, code: string): Promise<void> {
    const result = await bindings.pair(adapter.id, message.chatId, message.senderId, code);
    if (!result.ok) {
      await reply(adapter, message.chatId, result.error);
      return;
    }
    const conversation = host.conversation(result.binding.conversationId);
    if (conversation === undefined) {
      await bindings.removeByChat(adapter.id, message.chatId);
      await reply(adapter, message.chatId, TEXT.gone);
      return;
    }
    ensureWatcher(result.binding);
    await reply(adapter, message.chatId, `已绑定对话「${conversation.title || "未命名对话"}」。现在可以直接发指令。`);
  }

  async function answer(adapter: ImAdapter, message: InboundMessage, conversationId: string, request: PendingRequest, text: string): Promise<void> {
    const chosen = decisionFor(request, text);
    if (chosen === undefined) {
      await reply(adapter, message.chatId, TEXT.notAnswer);
      await adapter.postPrompt(message.chatId, viewOf(request)).catch(report);
      return;
    }
    const result = host.respond(conversationId, request.requestId, chosen.decision);
    if (!result.ok) {
      await reply(adapter, message.chatId, `${TEXT.resolvedElsewhere}（${result.error}）`);
      return;
    }
    host.annotate(conversationId, request.itemId, {
      resolvedBy: { channel: adapter.id, senderId: message.senderId, ...(message.senderName === undefined ? {} : { senderName: message.senderName }) },
    });
    await reply(adapter, message.chatId, `已应答：${chosen.label}`);
  }

  async function dispatch(adapter: ImAdapter, message: InboundMessage): Promise<void> {
    const text = message.text.trim();
    if (text.length === 0) return;
    const verdict = admission.check(adapter, message);
    if (verdict === "ignore") return;
    if (verdict === "refuse") {
      await reply(adapter, message.chatId, REFUSAL_TEXT);
      return;
    }
    if (message.type !== undefined && message.type !== "text") {
      await reply(adapter, message.chatId, TEXT.unsupported);
      return;
    }
    const pair = PAIR_RE.exec(text);
    if (pair?.[1] !== undefined) {
      await pairCommand(adapter, message, pair[1]);
      return;
    }
    const binding = bindings.findByChat(adapter.id, message.chatId);
    if (binding === undefined) {
      await reply(adapter, message.chatId, `还没有绑定对话。请在 fleet 的对话菜单里点「绑定${adapter.label}」获取配对码，然后发送 pair NNNNNN。`);
      return;
    }
    const conversation = host.conversation(binding.conversationId);
    if (conversation === undefined) {
      await reply(adapter, message.chatId, TEXT.gone);
      return;
    }
    // 派发时复查：绑定之后用户可能在 fleet 里把权限改成了提权模式
    const problem = imPermissionProblem(conversation);
    if (problem !== undefined) {
      await reply(adapter, message.chatId, problem);
      return;
    }
    if (STOP_WORDS.has(text.toLowerCase())) {
      const cancelled = host.cancel(conversation.id);
      await reply(adapter, message.chatId, cancelled.ok ? TEXT.stopped : TEXT.stopIdle);
      return;
    }
    const snapshot = conversation.status === "running" ? host.snapshot(conversation.id) : undefined;
    if (snapshot !== undefined) {
      const request = pendingRequests(snapshot.timeline)[0];
      if (request !== undefined) {
        await answer(adapter, message, conversation.id, request, text);
        return;
      }
      if (hasUnanswerableRequest(snapshot.timeline)) {
        await reply(adapter, message.chatId, TEXT.unanswerable);
        return;
      }
    }
    const result = await host.prompt(conversation.id, {
      text,
      origin: "im",
      originDetail: {
        channel: adapter.id,
        senderId: message.senderId,
        chatId: message.chatId,
        messageId: message.messageId,
        ...(message.senderName === undefined ? {} : { senderName: message.senderName }),
      },
    });
    if (!result.ok) await reply(adapter, message.chatId, `发送失败：${result.error}`);
    else if (result.queued === true) await reply(adapter, message.chatId, TEXT.queued);
  }

  // 同一会话的消息串行处理：连续两条消息的判定（配对 / 应答 / 排队）不能交错
  function onInbound(adapter: ImAdapter, message: InboundMessage): void {
    const key = chatKey(adapter.id, message.chatId);
    const run = (chains.get(key) ?? Promise.resolve()).then(() => dispatch(adapter, message));
    const tail = run.catch(report);
    chains.set(key, tail);
    void tail.then(() => {
      if (chains.get(key) === tail) chains.delete(key);
    });
  }

  return {
    async idle() {
      while (chains.size > 0) await Promise.all([...chains.values()]);
    },
    async start() {
      for (const binding of bindings.list()) ensureWatcher(binding);
      for (const adapter of adapters) {
        try {
          await adapter.start((message) => {
            onInbound(adapter, message);
          });
        } catch (error) {
          report(error);
        }
      }
    },
    async dispose() {
      for (const key of [...watchers.keys()]) dropWatcher(key);
      chains.clear();
      await Promise.all(
        adapters.map((adapter) =>
          adapter.stop().catch((error: unknown) => {
            report(error);
          }),
        ),
      );
    },
    channels: () => adapters.map((adapter) => ({ id: adapter.id, label: adapter.label, ...adapter.status() })),
    listBindings: () =>
      bindings.list().map((binding) => {
        const conversation = host.conversation(binding.conversationId);
        return { ...binding, title: conversation?.title ?? "", missing: conversation === undefined };
      }),
    async beginPair(channel, conversationId) {
      const adapter = adapters.find((candidate) => candidate.id === channel);
      if (adapter === undefined) return { ok: false, error: "未知通道", notFound: true };
      if (adapter.status().state !== "online") return { ok: false, error: `${adapter.label} 通道未连接` };
      const conversation = host.conversation(conversationId);
      if (conversation === undefined) return { ok: false, error: "对话不存在", notFound: true };
      const problem = imPermissionProblem(conversation);
      if (problem !== undefined) return { ok: false, error: problem };
      const safe = safePermissionMode(conversation.kind);
      if (safe !== undefined && (conversation.permissionMode === undefined || conversation.permissionMode === "")) {
        // 运行中改不了配置（会杀进程）：等回合结束再配对
        const configured = await host.configure(conversationId, { permissionMode: safe });
        if (!configured.ok) return configured;
      }
      return { ok: true, ...bindings.beginPair(channel, conversationId) };
    },
    async unbind(channel, conversationId) {
      const binding = bindings.findByConversation(channel, conversationId);
      if (binding === undefined) return false;
      dropWatcher(chatKey(binding.channel, binding.chatId), "已解绑");
      return bindings.removeByConversation(channel, conversationId);
    },
  };
}
