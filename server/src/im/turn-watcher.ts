import { firstLine } from "../agents/text.js";
import type { BroadcastPayload, TranscriptEvent, TurnEndEvent } from "../agents/types.js";
import type { Outbox } from "./outbox.js";
import { pendingFromItem, viewOf } from "./pending.js";
import type { PendingRequest } from "./pending.js";
import { clipText, statusLine, turnSummary } from "./render.js";
import type { TurnHost } from "./turn-host.js";
import type { ImAdapter, StatusHandle } from "./types.js";

export const STATUS_INTERVAL_MS = 3000;

const START_TEXT = "已收到，正在处理…";

interface ImTurn {
  startedAt: number;
  // item-final 不带 kind：按 itemId 记住 item-start 时的种类
  kinds: Map<string, string>;
  pending: Map<string, PendingRequest>;
  posted: Set<string>;
  handle: StatusHandle | undefined;
  statusText: string;
  statusAt: number;
  timer: NodeJS.Timeout | undefined;
  answer: string;
  tools: number;
  summary: string | undefined;
}

export interface TurnWatcherDeps {
  adapter: ImAdapter;
  host: Pick<TurnHost, "subscribe">;
  outbox: Outbox;
  chatId: string;
  conversationId: string;
  now(): number;
  warn?(message: string): void;
  onGone?(): void;
  statusIntervalMs?: number;
}

export interface TurnWatcher {
  handle(payload: BroadcastPayload): void;
  // 停看：挂着 IM 回合时把状态消息收尾成 reason
  dispose(reason?: string): void;
}

// 盯着一个已绑定对话的事件流，把「由本通道发起的回合」翻译成 IM 消息：
// 节流的状态行、待应答请求、回合结束后的最终答复。别的来源发起的回合一律不碰
export function createTurnWatcher(deps: TurnWatcherDeps): TurnWatcher {
  const { adapter, outbox, chatId } = deps;
  const now = deps.now;
  const interval = deps.statusIntervalMs ?? STATUS_INTERVAL_MS;
  let current: ImTurn | undefined;

  function report(error: unknown): void {
    deps.warn?.(`IM 通道 ${adapter.id} 发送失败：${error instanceof Error ? error.message : String(error)}`);
  }

  function endTurn(turn: ImTurn, summary: string, answer: string | undefined): void {
    turn.summary = summary;
    if (turn.timer !== undefined) {
      clearTimeout(turn.timer);
      turn.timer = undefined;
    }
    const handle = turn.handle;
    turn.handle = undefined;
    if (handle !== undefined) void handle.close(summary).catch(report);
    if (answer !== undefined) void outbox.enqueue(adapter.id, chatId, answer).catch(report);
  }

  function beginTurn(): void {
    if (current !== undefined) endTurn(current, "已结束", undefined);
    const turn: ImTurn = {
      startedAt: now(),
      kinds: new Map(),
      pending: new Map(),
      posted: new Set(),
      handle: undefined,
      statusText: "",
      statusAt: now(),
      timer: undefined,
      answer: "",
      tools: 0,
      summary: undefined,
    };
    current = turn;
    void adapter.postStatus(chatId, START_TEXT).then(
      (handle) => {
        // 回合在状态消息发出去之前就结束了：直接收尾，不留一条永远「处理中」的消息
        if (turn.summary !== undefined) {
          void handle.close(turn.summary).catch(report);
          return;
        }
        turn.handle = handle;
        if (turn.statusText.length > 0) flushStatus(turn);
      },
      report,
    );
  }

  function flushStatus(turn: ImTurn): void {
    if (turn.handle === undefined || turn.summary !== undefined) return;
    turn.statusAt = now();
    void turn.handle.update(turn.statusText).catch(report);
  }

  // 限频：两次更新至少隔一个间隔，间隔内的变化合并成一次尾随刷新；内容没变不发
  function setStatus(turn: ImTurn, text: string): void {
    if (!adapter.capabilities.editMessage || text === turn.statusText) return;
    turn.statusText = text;
    const wait = interval - (now() - turn.statusAt);
    if (wait <= 0) {
      flushStatus(turn);
      return;
    }
    if (turn.timer !== undefined) return;
    turn.timer = setTimeout(() => {
      turn.timer = undefined;
      flushStatus(turn);
    }, wait);
    turn.timer.unref();
  }

  // 同一时刻只把最早那条待应答请求发到 IM；它处理掉之后再发下一条
  function postNextPrompt(turn: ImTurn): void {
    const [itemId, request] = [...turn.pending][0] ?? [];
    if (itemId === undefined || request === undefined || turn.posted.has(itemId)) return;
    turn.posted.add(itemId);
    void adapter.postPrompt(chatId, viewOf(request)).catch(report);
  }

  function onItemEvent(turn: ImTurn, event: TranscriptEvent): void {
    if (event.type === "item-start") {
      turn.kinds.set(event.itemId, event.kind);
      if (event.kind === "tool") {
        turn.tools += 1;
        setStatus(turn, statusLine(event.toolName, event.title));
      } else if (event.kind === "reasoning") setStatus(turn, "思考中…");
      else if (event.kind === "assistant") setStatus(turn, "正在生成回复…");
      const request = pendingFromItem(event);
      if (request !== undefined && !turn.pending.has(event.itemId)) {
        turn.pending.set(event.itemId, request);
        postNextPrompt(turn);
      }
      return;
    }
    if (event.type !== "item-final") return;
    // delta 不落库：最终答复只能取 item-final 带来的完整正文
    if (turn.kinds.get(event.itemId) === "assistant" && typeof event.patch.text === "string" && event.patch.text.trim().length > 0) {
      turn.answer = event.patch.text;
    }
    if (turn.pending.delete(event.itemId)) postNextPrompt(turn);
  }

  function finalAnswer(turn: ImTurn, event: TurnEndEvent): string | undefined {
    if (event.status === "cancelled") return undefined;
    if (turn.answer.trim().length > 0) return turn.answer;
    if (event.status === "error") return `回合失败：${firstLine(event.error, 300) || "未知错误"}`;
    return "（本回合没有文字回复）";
  }

  function handle(payload: BroadcastPayload): void {
    if (payload.kind === "notice") {
      if (payload.code === "deleted") deps.onGone?.();
      return;
    }
    if (payload.kind !== "event") return;
    const event = payload.event;
    if (event.type === "user-message") {
      const detail = event.originDetail;
      if (event.origin === "im" && detail?.channel === adapter.id && detail.chatId === chatId) beginTurn();
      return;
    }
    const turn = current;
    if (turn === undefined) return;
    if (event.type === "turn-end") {
      current = undefined;
      const answer = finalAnswer(turn, event);
      endTurn(turn, turnSummary(event.status, turn.tools, now() - turn.startedAt), answer === undefined ? undefined : clipText(answer, adapter.capabilities.maxTextBytes));
      return;
    }
    onItemEvent(turn, event);
  }

  const unsubscribe = deps.host.subscribe(deps.conversationId, handle);

  return {
    handle,
    dispose(reason = "服务已停止") {
      unsubscribe();
      if (current !== undefined) {
        endTurn(current, reason, undefined);
        current = undefined;
      }
    },
  };
}
