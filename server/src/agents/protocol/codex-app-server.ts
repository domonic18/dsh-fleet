import type { ApprovalOption, ItemPatch, Protocol, ProtocolHooks, ProtocolStartOptions, Question, RespondResult, TurnUsage } from "../types.js";
import { summarize, truncate } from "../text.js";
import type { PromptInput } from "../attachments.js";
import {
  APPROVAL_METHODS,
  APPROVAL_OPTIONS,
  buildAnswers,
  codexInitializeParams,
  codexThreadParams,
  extractThreadId,
  normalizeQuestions,
} from "./codex-helpers.js";
import { createCodexItems } from "./codex-items.js";
import { classifyMessage, errorResponse, notification, parseJsonLine, request, rpcErrorMessage, successResponse } from "./jsonrpc.js";
import type { JsonMessage } from "./jsonrpc.js";

export { codexThreadParams } from "./codex-helpers.js";

interface PendingUserRequest {
  kind: "approval" | "question";
  jsonId: unknown;
  itemId: string;
  options?: ApprovalOption[];
  questions?: Question[];
}

interface ProtocolOptions extends ProtocolStartOptions {
  sessionRef?: string;
}

// Codex app-server：stdio JSON-RPC，线程(thread)持久，turn 内发 item 通知、服务端反向请求审批/提问。
export function createCodexProtocol(hooks: ProtocolHooks): Protocol {
  const { write, emit, delta, meta } = hooks;
  let nextId = 1;
  let options: ProtocolOptions = { cwd: "" };
  let ready = false;
  let threadId: string | undefined;
  let threadEffortSent = false;
  let threadRetried = false;
  let turnActive = false;
  let cancelRequested = false;
  let interruptSent = false;
  const pendingRequests = new Map<number, { kind: string; params?: unknown }>();
  const pendingPrompts: PromptInput[] = [];
  const pendingUserRequests = new Map<string, PendingUserRequest>();
  const items = createCodexItems({ emit, delta });

  function sendLine(message: unknown): void {
    try {
      write(typeof message === "string" ? message : JSON.stringify(message));
    } catch {
      /* stdin 已关闭 */
    }
  }

  function startErrorItem(itemId: string, text: string): void {
    items.markStarted(itemId);
    emit({ type: "item-start", itemId, kind: "error", text, status: "failed" });
  }

  function failHandshake(message: string): void {
    pendingPrompts.length = 0;
    const itemId = `codex-error-${String(nextId++)}`;
    startErrorItem(itemId, truncate(message, 2000));
    if (turnActive) closeTurn("error", truncate(message, 2000));
  }

  function closeTurn(status: "ok" | "error" | "cancelled", error?: string, usage?: TurnUsage): void {
    items.closeTurn();
    for (const pending of pendingUserRequests.values()) {
      emit({ type: "item-final", itemId: pending.itemId, patch: { status: "cancelled" } });
    }
    pendingUserRequests.clear();
    turnActive = false;
    cancelRequested = false;
    interruptSent = false;
    if (error === undefined) emit({ type: "turn-end", status, ...(usage === undefined ? {} : { usage }) });
    else emit({ type: "turn-end", status, error, ...(usage === undefined ? {} : { usage }) });
  }

  // app-server 的 turn.usage 只取非负数值的已知键，缺失不带
  function pickTurnUsage(raw: unknown): TurnUsage | undefined {
    if (raw === null || typeof raw !== "object") return undefined;
    const record = raw as Record<string, unknown>;
    const usage: TurnUsage = {};
    for (const [key, source] of [
      ["inputTokens", record.input_tokens],
      ["outputTokens", record.output_tokens],
    ] as const) {
      if (typeof source === "number" && Number.isFinite(source) && source >= 0) usage[key] = source;
    }
    return Object.keys(usage).length > 0 ? usage : undefined;
  }

  // 附件在 manager 层对 codex 直接拒绝，这里只消费文本
  function sendTurnStart(text: string): void {
    turnActive = true;
    interruptSent = false;
    const id = nextId++;
    pendingRequests.set(id, { kind: "turn" });
    sendLine(request(id, "turn/start", { threadId, input: [{ type: "text", text }] }));
  }

  function flushPrompts(): void {
    while (ready && threadId !== undefined && pendingPrompts.length > 0) {
      const input = pendingPrompts.shift();
      if (input !== undefined) sendTurnStart(input.text);
    }
  }

  function sendInterrupt(): void {
    if (threadId === undefined || interruptSent) return;
    interruptSent = true;
    const id = nextId++;
    pendingRequests.set(id, { kind: "interrupt" });
    sendLine(request(id, "turn/interrupt", { threadId }));
  }

  function sendThreadRequest(method: string, params: unknown): void {
    const id = nextId++;
    pendingRequests.set(id, { kind: "thread" });
    sendLine(request(id, method, params));
  }

  // 首回合带思考深度握手；app-server 不认时回退不带重试一次（thread/start 与 thread/resume 同）
  function openThread(withEffort: boolean): void {
    const effort = withEffort && typeof options.effort === "string" && options.effort.length > 0 ? options.effort : undefined;
    threadEffortSent = effort !== undefined;
    if (typeof options.sessionRef === "string" && options.sessionRef.length > 0) {
      const params: Record<string, unknown> = { threadId: options.sessionRef };
      if (effort !== undefined) params.config = { model_reasoning_effort: effort };
      sendThreadRequest("thread/resume", params);
      return;
    }
    const params: Record<string, unknown> = { ...codexThreadParams(options) };
    if (effort === undefined) delete params.config;
    sendThreadRequest("thread/start", params);
  }

  function handleResponse(message: JsonMessage): void {
    const pending = pendingRequests.get(message.id as number);
    pendingRequests.delete(message.id as number);
    const kind = pending?.kind ?? "other";
    if (kind === "initialize") {
      if (message.error !== undefined && message.error !== null) {
        failHandshake(`initialize 失败：${rpcErrorMessage(message.error)}`);
        return;
      }
      sendLine(notification("initialized", {}));
      openThread(true);
      return;
    }
    if (kind === "thread") {
      if (message.error !== undefined && message.error !== null) {
        if (threadEffortSent && !threadRetried) {
          threadRetried = true;
          openThread(false);
          return;
        }
        failHandshake(`会话不可用：${rpcErrorMessage(message.error)}。请新建对话。`);
        return;
      }
      const threadIdValue = extractThreadId(message.result);
      if (threadIdValue === undefined) {
        failHandshake("会话响应缺少 threadId");
        return;
      }
      threadId = threadIdValue;
      ready = true;
      meta({ sessionRef: threadIdValue });
      const result = message.result as Record<string, unknown> | undefined;
      const thread = result?.thread as Record<string, unknown> | undefined;
      const model = result?.model ?? thread?.model;
      if (typeof model === "string" && model.length > 0) meta({ model });
      flushPrompts();
      return;
    }
    if (kind === "turn") {
      if (message.error !== undefined && message.error !== null) {
        closeTurn("error", `发送消息失败：${rpcErrorMessage(message.error)}`);
        return;
      }
      if (cancelRequested) sendInterrupt();
    }
  }

  function handleServerRequest(classified: { id: unknown; method: string; params: unknown }): void {
    const requestKey = String(classified.id);
    if (APPROVAL_METHODS.has(classified.method)) {
      const itemId = `codex-approval-${requestKey}`;
      const title =
        classified.method === "item/commandExecution/requestApproval"
          ? "命令执行审批"
          : classified.method === "item/fileChange/requestApproval"
            ? "文件修改审批"
            : "权限审批";
      const params = classified.params as Record<string, unknown> | undefined;
      const detail = summarize(params?.reason ?? params?.command ?? classified.params ?? "");
      pendingUserRequests.set(requestKey, { kind: "approval", jsonId: classified.id, itemId, options: APPROVAL_OPTIONS });
      items.markStarted(itemId);
      const patch: ItemPatch = { requestId: requestKey, title, options: APPROVAL_OPTIONS, status: "pending" };
      if (detail.length > 0) patch.detail = truncate(detail, 1000);
      emit({ type: "item-start", itemId, kind: "approval", ...patch });
      return;
    }
    if (classified.method === "item/tool/requestUserInput") {
      const itemId = `codex-question-${requestKey}`;
      const params = classified.params as Record<string, unknown> | undefined;
      const questions = normalizeQuestions(params?.questions);
      pendingUserRequests.set(requestKey, { kind: "question", jsonId: classified.id, itemId, questions });
      items.markStarted(itemId);
      emit({ type: "item-start", itemId, kind: "question", requestId: requestKey, questions, status: "pending" });
      return;
    }
    sendLine(errorResponse(classified.id, -32601, "method not supported"));
  }

  function isDeltaMethod(method: string): boolean {
    return method === "item/agentMessage/delta" || method.startsWith("item/reasoning/") || method.endsWith("outputDelta");
  }

  function handleNotification(classified: { method: string; params: unknown }): void {
    const record = (classified.params ?? {}) as Record<string, unknown>;
    if (classified.method === "turn/started") {
      if (cancelRequested) sendInterrupt();
      return;
    }
    if (classified.method === "turn/completed") {
      const turn = (record.turn ?? record) as Record<string, unknown>;
      const status = typeof turn.status === "string" ? turn.status : undefined;
      const errorRecord = turn.error as Record<string, unknown> | string | undefined;
      const errorMessage = typeof errorRecord === "object" && errorRecord !== null && typeof errorRecord.message === "string"
        ? errorRecord.message
        : typeof errorRecord === "string"
          ? errorRecord
          : undefined;
      let endStatus: "ok" | "error" | "cancelled" = "ok";
      let error: string | undefined;
      if (cancelRequested || status === "interrupted") endStatus = "cancelled";
      else if (status === "failed" || errorMessage !== undefined) {
        endStatus = "error";
        error = truncate(errorMessage ?? "回合失败", 2000);
      }
      if (turnActive) closeTurn(endStatus, error, pickTurnUsage(turn.usage));
      return;
    }
    if (classified.method === "item/started") {
      items.handleItemStarted(record);
      return;
    }
    if (classified.method === "item/completed") {
      items.handleItemCompleted(record);
      return;
    }
    if (isDeltaMethod(classified.method)) items.handleDelta(classified.method, record);
  }

  function start(opts: ProtocolStartOptions): void {
    options = opts ?? {};
    nextId = 1;
    ready = false;
    threadId = undefined;
    threadEffortSent = false;
    threadRetried = false;
    turnActive = false;
    cancelRequested = false;
    interruptSent = false;
    pendingRequests.clear();
    pendingPrompts.length = 0;
    pendingUserRequests.clear();
    items.reset();
    const id = nextId++;
    pendingRequests.set(id, { kind: "initialize" });
    sendLine(request(id, "initialize", codexInitializeParams()));
  }

  function prompt(input: PromptInput): void {
    cancelRequested = false;
    turnActive = true;
    if (ready && threadId !== undefined) sendTurnStart(input.text);
    else pendingPrompts.push(input);
  }

  function respond(requestId: string, decision: Record<string, unknown>): RespondResult {
    const pending = pendingUserRequests.get(String(requestId));
    if (pending === undefined) return { ok: false, error: "未知或已处理的请求" };
    if (pending.kind === "approval") {
      const optionId = typeof decision.optionId === "string" ? decision.optionId : "";
      const option = (pending.options ?? APPROVAL_OPTIONS).find((candidate) => candidate.id === optionId);
      if (option === undefined) return { ok: false, error: "无效的审批选项" };
      sendLine(successResponse(pending.jsonId, { decision: option.id }));
      pendingUserRequests.delete(String(requestId));
      emit({ type: "item-final", itemId: pending.itemId, patch: { status: "resolved", decision: { optionId: option.id, label: option.label } } });
      return { ok: true };
    }
    const answers = buildAnswers(pending.questions ?? [], decision.answers);
    if (answers === undefined) return { ok: false, error: "回答须覆盖全部问题，值为文本或文本数组" };
    sendLine(successResponse(pending.jsonId, { answers }));
    pendingUserRequests.delete(String(requestId));
    emit({ type: "item-final", itemId: pending.itemId, patch: { status: "answered", answers } });
    return { ok: true };
  }

  function cancel(): void {
    cancelRequested = true;
    if (turnActive && threadId !== undefined) sendInterrupt();
  }

  function handleLine(line: string): void {
    const message = parseJsonLine(line);
    if (message === undefined) return;
    const classified = classifyMessage(message);
    if (classified.kind === "response") handleResponse(message);
    else if (classified.kind === "request") handleServerRequest(classified);
    else if (classified.kind === "notification") handleNotification(classified);
  }

  return { start, prompt, respond, cancel, handleLine };
}
