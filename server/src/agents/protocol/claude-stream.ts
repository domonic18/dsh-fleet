import type { ItemPatch, Protocol, ProtocolHooks, ProtocolStartOptions, RespondResult, TurnStatus, TurnUsage } from "../types.js";
import { summarize, truncate } from "../text.js";
import { attachmentText } from "../attachments.js";
import type { PromptInput } from "../attachments.js";
import { createClaudeBlocks } from "./claude-blocks.js";
import { APPROVAL_OPTIONS } from "./claude-content.js";
import { parseJsonLine } from "./jsonrpc.js";
import { cancelPending, createItemTracker, createLineWriter, emitTurnEnd } from "./shared.js";

interface PendingApproval {
  itemId: string;
  input: unknown;
}

function nonNegative(value: unknown): number | undefined {
  return typeof value === "number" && Number.isFinite(value) && value >= 0 ? value : undefined;
}

// result 帧的统计字段随 CLI 版本漂移，只认已知键，缺失不带
function pickTurnUsage(message: Record<string, unknown>): TurnUsage | undefined {
  const raw = message.usage;
  const usage = raw !== null && typeof raw === "object" ? (raw as Record<string, unknown>) : {};
  const fields: [keyof TurnUsage, number | undefined][] = [
    ["durationMs", nonNegative(message.duration_ms)],
    ["inputTokens", nonNegative(usage.input_tokens)],
    ["outputTokens", nonNegative(usage.output_tokens)],
    ["cacheReadTokens", nonNegative(usage.cache_read_input_tokens)],
    ["cacheCreationTokens", nonNegative(usage.cache_creation_input_tokens)],
    ["costUsd", nonNegative(message.total_cost_usd)],
  ];
  const picked: TurnUsage = {};
  for (const [key, value] of fields) {
    if (value !== undefined) picked[key] = value;
  }
  return Object.keys(picked).length > 0 ? picked : undefined;
}

// Claude 风格 stream-json(Claude Code 与 WorkBuddy 共用)：一轮 = 若干 assistant 消息 + tool_result + result。
export function createClaudeStreamProtocol(hooks: ProtocolHooks): Protocol {
  const { write, emit, delta, meta } = hooks;
  let lastSessionRef: string | undefined;
  const startedItems = createItemTracker(emit);
  const pendingApprovals = new Map<string, PendingApproval>();
  let cancelRequested = false;
  let interruptCounter = 0;
  let turnActive = false;
  let turnSeq = 0;

  const blocks = createClaudeBlocks({
    emit,
    delta,
    startItem(itemId, kind, extra = {}) {
      startedItems.startItem(itemId, kind, extra);
    },
  });
  const sendLine = createLineWriter(write);

  let statusNoticeKey = "";
  let statusNoticeStarted = false;

  function emitStatusNotice(key: string, text: string): void {
    if (key === statusNoticeKey) return;
    statusNoticeKey = key;
    const itemId = `claude-status-${String(turnSeq)}`;
    if (!statusNoticeStarted) {
      statusNoticeStarted = true;
      emit({ type: "item-start", itemId, kind: "notice", text, status: "done" });
      return;
    }
    emit({ type: "item-update", itemId, patch: { text, status: "done" } });
  }

  function handleSystemStatus(message: Record<string, unknown>): void {
    if (message.subtype === "status" && message.status === "compacting") {
      emitStatusNotice(`compacting-${String(turnSeq)}`, "历史上下文较大，Claude 正在自动压缩会话记录，完成后会继续回答…");
      return;
    }
    if (message.subtype === "compact_boundary") {
      emitStatusNotice(`compacted-${String(turnSeq)}`, "历史上下文已压缩完成，正在生成回答…");
      return;
    }
    if (message.subtype === "api_retry") {
      const attempt = nonNegative(message.attempt);
      const maxRetries = nonNegative(message.max_retries ?? message.maxRetries);
      const delayMs = nonNegative(message.retry_delay_ms ?? message.retry_wait_ms);
      const code = message.error_status ?? message.errorStatus ?? message.error;
      const detail = typeof code === "number" ? `HTTP ${String(code)}` : typeof code === "string" ? truncate(code, 120) : "";
      const retryPart = `第 ${attempt !== undefined ? String(attempt) : "?"}${maxRetries !== undefined ? `/${String(maxRetries)}` : ""} 次重试`;
      const delayPart = delayMs !== undefined ? `${String(Math.max(1, Math.round(delayMs / 1000)))} 秒后进行` : "稍后进行";
      emitStatusNotice(`retry-${String(turnSeq)}-${String(attempt ?? 0)}`, `上游模型请求未成功${detail.length > 0 ? `（${detail}）` : ""}，${delayPart}${retryPart}…`);
    }
  }

  function captureSession(ref: unknown): void {
    if (typeof ref === "string" && ref.length > 0 && ref !== lastSessionRef) {
      lastSessionRef = ref;
      meta({ sessionRef: ref });
    }
  }

  function handleControlRequest(message: Record<string, unknown>): void {
    const request = message.request;
    if (request === null || typeof request !== "object" || (request as Record<string, unknown>).subtype !== "can_use_tool") return;
    const typed = request as Record<string, unknown>;
    const requestId = typeof message.request_id === "string" ? message.request_id : String(message.request_id ?? "");
    if (requestId.length === 0) return;
    const itemId = `approval-${requestId}`;
    const toolName = typeof typed.tool_name === "string" && typed.tool_name.length > 0 ? typed.tool_name : "tool";
    const title = typeof typed.display_name === "string" && typed.display_name.length > 0 ? typed.display_name : toolName;
    const input = summarize(typed.input);
    pendingApprovals.set(requestId, { itemId, input: typed.input });
    const metaFields: ItemPatch = {
      requestId,
      title,
      options: APPROVAL_OPTIONS,
      status: "pending",
    };
    if (typeof typed.description === "string" && typed.description.length > 0) metaFields.detail = truncate(typed.description, 1000);
    if (input.length > 0) metaFields.input = input;
    startedItems.startItem(itemId, "approval", metaFields);
  }

  function pickError(message: Record<string, unknown>): string {
    if (Array.isArray(message.errors)) {
      const joined = (message.errors as unknown[])
        .filter((item): item is string => typeof item === "string" && item.length > 0)
        .join("; ");
      if (joined.length > 0) return truncate(joined, 2000);
    }
    if (typeof message.result === "string" && message.result.length > 0) return truncate(message.result, 2000);
    if (typeof message.subtype === "string" && message.subtype.length > 0) return message.subtype;
    return "执行失败";
  }

  function handleResult(message: Record<string, unknown>): void {
    captureSession(message.session_id);
    blocks.finalizeOpenItems();
    cancelPending(pendingApprovals, emit);
    const cancelled = cancelRequested;
    cancelRequested = false;
    turnActive = false;
    let status: TurnStatus = "ok";
    let error: string | undefined;
    if (cancelled) {
      status = "cancelled";
    } else if (message.is_error === true || (typeof message.subtype === "string" && message.subtype !== "success")) {
      status = "error";
      error = pickError(message);
    }
    emitTurnEnd(emit, status, error, pickTurnUsage(message));
  }

  function start(opts: ProtocolStartOptions): void {
    lastSessionRef = undefined;
    startedItems.reset();
    pendingApprovals.clear();
    cancelRequested = false;
    interruptCounter = 0;
    turnActive = false;
    turnSeq = 0;
    statusNoticeKey = "";
    statusNoticeStarted = false;
    blocks.reset();
    if (opts.sessionRef) lastSessionRef = opts.sessionRef;
  }

  // 图片走 base64 内容块；文件不进内容，只在文本里追加暂存路径让 CLI 自己读（dsh-Go 同机制）
  function prompt(input: PromptInput): void {
    turnActive = true;
    turnSeq += 1;
    statusNoticeKey = "";
    statusNoticeStarted = false;
    cancelRequested = false;
    const attachments = input.attachments ?? [];
    const text = attachmentText(input);
    const content: Record<string, unknown>[] = [];
    if (text.length > 0 || attachments.length === 0) content.push({ type: "text", text });
    for (const image of attachments) {
      if (image.kind === "image" && image.data !== undefined) {
        content.push({ type: "image", source: { type: "base64", media_type: image.mimeType, data: image.data } });
      }
    }
    sendLine({ type: "user", message: { role: "user", content } });
  }

  function respond(requestId: string, decision: Record<string, unknown>): RespondResult {
    const pending = pendingApprovals.get(requestId);
    if (pending === undefined) return { ok: false, error: "未知或已处理的审批请求" };
    const optionId = decision.optionId;
    const option = APPROVAL_OPTIONS.find((candidate) => candidate.id === optionId);
    if (option === undefined) return { ok: false, error: "审批选项须为 allow 或 deny" };
    if (option.id === "allow") {
      sendLine({
        type: "control_response",
        response: {
          subtype: "success",
          request_id: requestId,
          response: { behavior: "allow", updatedInput: pending.input ?? {} },
        },
      });
    } else {
      sendLine({
        type: "control_response",
        response: {
          subtype: "success",
          request_id: requestId,
          response: { behavior: "deny", message: "用户拒绝" },
        },
      });
    }
    pendingApprovals.delete(requestId);
    emit({ type: "item-final", itemId: pending.itemId, patch: { status: "resolved", decision: { optionId: option.id, label: option.label } } });
    return { ok: true };
  }

  function cancel(): void {
    cancelRequested = true;
    if (!turnActive) return;
    interruptCounter += 1;
    sendLine({
      type: "control_request",
      request_id: `fleet-interrupt-${String(interruptCounter)}`,
      request: { subtype: "interrupt" },
    });
  }

  function handleLine(line: string): void {
    const message = parseJsonLine(line);
    if (message === undefined) return;
    switch (message.type) {
      case "system": {
        if (message.subtype === "init") {
          captureSession(message.session_id);
          if (typeof message.model === "string" && message.model.length > 0) meta({ model: message.model });
        } else {
          handleSystemStatus(message);
        }
        return;
      }
      case "stream_event":
        blocks.handleStreamEvent(message.event);
        return;
      case "assistant": {
        captureSession(message.session_id);
        const inner = message.message;
        if (inner === null || typeof inner !== "object") return;
        const record = inner as Record<string, unknown>;
        if (typeof record.model === "string" && record.model.length > 0) meta({ model: record.model });
        blocks.handleAssistantContent(record);
        return;
      }
      case "user":
        captureSession(message.session_id);
        blocks.handleUserToolResults(message.message);
        return;
      case "control_request":
        handleControlRequest(message);
        return;
      case "result":
        handleResult(message);
        return;
      default:
        return;
    }
  }

  return { start, prompt, respond, cancel, handleLine };
}
