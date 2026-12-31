import type { PromptInput } from "../attachments.js";
import type { ItemPatch, TranscriptEvent, TurnEndEvent, TurnStatus, TurnUsage } from "../types.js";
import { classifyMessage, errorResponse, parseJsonLine } from "./jsonrpc.js";
import type { JsonMessage } from "./jsonrpc.js";

// 三套协议共用的截断上限：助手/思考正文与工具输出
export const MAX_TEXT = 20000;
export const MAX_OUTPUT = 8000;

export type Emit = (event: TranscriptEvent) => void;

// 写 stdin 的容错包装：子进程已退出时静默丢弃，不把异常漏进协议状态机
export function createLineWriter(write: (line: string) => void): (message: unknown) => void {
  return (message) => {
    try {
      write(typeof message === "string" ? message : JSON.stringify(message));
    } catch {
      /* stdin 已关闭 */
    }
  };
}

// 回合收尾事件：error / usage 缺失时不带对应键
export function emitTurnEnd(emit: Emit, status: TurnStatus, error?: string, usage?: TurnUsage): void {
  const event: TurnEndEvent = { type: "turn-end", status };
  if (error !== undefined) event.error = error;
  if (usage !== undefined) event.usage = usage;
  emit(event);
}

// 回合收尾时给仍挂着的审批/提问补 cancelled 终态；需要先回对端的（ACP 取消权限）走 beforeCancel
export function cancelPending<T extends { itemId: string }>(pending: Map<string, T>, emit: Emit, beforeCancel?: (value: T) => void): void {
  for (const value of pending.values()) {
    beforeCancel?.(value);
    emit({ type: "item-final", itemId: value.itemId, patch: { status: "cancelled" } });
  }
  pending.clear();
}

export interface ItemTracker {
  startItem(itemId: string, kind: string, extra?: object): void;
  markStarted(itemId: string): void;
  has(itemId: string): boolean;
  reset(): void;
}

// 协议侧条目登记：同一 itemId 只发一次 item-start（流式增量与全量消息会用同一 id 各到一遍）
export function createItemTracker(emit: Emit): ItemTracker {
  const started = new Set<string>();
  return {
    startItem(itemId, kind, extra) {
      if (started.has(itemId)) return;
      started.add(itemId);
      emit({ type: "item-start", itemId, kind, ...((extra ?? {}) as ItemPatch) });
    },
    markStarted(itemId) {
      started.add(itemId);
    },
    has(itemId) {
      return started.has(itemId);
    },
    reset() {
      started.clear();
    },
  };
}

export interface PromptQueue {
  // 握手完成（会话就绪）后调用：之后的 prompt 直发
  open(): void;
  // 清空排队并回到未就绪（启动 / 握手失败）
  close(): void;
  submit(input: PromptInput): void;
  // 补发握手期间排队的消息（就绪后按序发出，可连续到对端回话前）
  flush(): void;
}

export function createPromptQueue(send: (input: PromptInput) => void): PromptQueue {
  let open = false;
  const pending: PromptInput[] = [];
  return {
    open() {
      open = true;
    },
    close() {
      open = false;
      pending.length = 0;
    },
    submit(input) {
      if (open) send(input);
      else pending.push(input);
    },
    flush() {
      while (open && pending.length > 0) {
        const next = pending.shift();
        if (next !== undefined) send(next);
      }
    },
  };
}

export interface JsonRpcHandlers {
  response(message: JsonMessage): void;
  notification(classified: { method: string; params: unknown }): void;
  // 返回 false 时按 JSON-RPC 规范统一回「method not supported」
  request(classified: { id: unknown; method: string; params: unknown }): boolean;
}

// JSON-RPC 会话协议共用的收行分发：解析、分类、按 response / notification / request 派发
export function createJsonRpcLineHandler(sendLine: (message: unknown) => void, handlers: JsonRpcHandlers): (line: string) => void {
  return (line) => {
    const message = parseJsonLine(line);
    if (message === undefined) return;
    const classified = classifyMessage(message);
    if (classified.kind === "response") handlers.response(message);
    else if (classified.kind === "notification") handlers.notification(classified);
    else if (classified.kind === "request" && !handlers.request(classified)) {
      sendLine(errorResponse(classified.id, -32601, "method not supported"));
    }
  };
}
