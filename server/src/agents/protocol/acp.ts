import { PACKAGE_VERSION } from "../../shared/version.js";
import type { ApprovalOption, ItemPatch, Protocol, ProtocolHooks, ProtocolStartOptions, RespondResult, TurnStatus } from "../types.js";
import { truncate } from "../text.js";
import { attachmentText } from "../attachments.js";
import type { PromptInput } from "../attachments.js";
import { normalizePermissionOptions } from "./acp-content.js";
import { createAcpItems } from "./acp-items.js";
import { classifyMessage, errorResponse, notification, parseJsonLine, request, rpcErrorMessage, successResponse } from "./jsonrpc.js";
import type { JsonMessage } from "./jsonrpc.js";

interface PendingPermission {
  jsonId: unknown;
  itemId: string;
  optionIds: Set<string>;
}

interface ProtocolOptions extends ProtocolStartOptions {
  sessionRef?: string;
}

// ACP: JSON-RPC 2.0 会话协议；session/update 通知流式输出，session/request_permission 反向请求权限。
export function createAcpProtocol(hooks: ProtocolHooks): Protocol {
  const { write, emit, meta } = hooks;
  let nextId = 1;
  let options: ProtocolOptions = { cwd: "" };
  let ready = false;
  let sessionId: string | undefined;
  let turnActive = false;
  let cancelRequested = false;
  const pendingRequests = new Map<number, { kind: string; params?: unknown }>();
  const pendingPrompts: PromptInput[] = [];
  const pendingPermissions = new Map<string, PendingPermission>();

  const items = createAcpItems({ emit, delta: hooks.delta });

  function sendLine(message: unknown): void {
    try {
      write(typeof message === "string" ? message : JSON.stringify(message));
    } catch {
      /* stdin 已关闭 */
    }
  }

  function closeTurn(status: TurnStatus, error?: string): void {
    items.finalizeActiveText();
    for (const [requestKey, pending] of pendingPermissions) {
      sendLine(successResponse(pending.jsonId, { outcome: { outcome: "cancelled" } }));
      emit({ type: "item-final", itemId: pending.itemId, patch: { status: "cancelled" } });
      pendingPermissions.delete(requestKey);
    }
    items.interruptOpenTools();
    turnActive = false;
    cancelRequested = false;
    if (error === undefined) emit({ type: "turn-end", status });
    else emit({ type: "turn-end", status, error });
  }

  function failHandshake(message: string): void {
    pendingPrompts.length = 0;
    const itemId = `acp-error-${String(nextId++)}`;
    items.startItem(itemId, "error", { text: truncate(message, 2000), status: "failed" });
    if (turnActive) closeTurn("error", truncate(message, 2000));
  }

  // 图片走 ACP 内容块；文件只在文本里追加暂存路径让 Agent 自己读
  function sendPrompt(input: PromptInput): void {
    turnActive = true;
    const attachments = input.attachments ?? [];
    const prompt: Record<string, unknown>[] = [{ type: "text", text: attachmentText(input) }];
    for (const image of attachments) {
      if (image.kind === "image" && image.data !== undefined) prompt.push({ type: "image", data: image.data, mimeType: image.mimeType });
    }
    const id = nextId++;
    pendingRequests.set(id, { kind: "prompt" });
    sendLine(request(id, "session/prompt", { sessionId, prompt }));
  }

  function flushPrompts(): void {
    while (ready && sessionId !== undefined && pendingPrompts.length > 0) {
      const input = pendingPrompts.shift();
      if (input !== undefined) sendPrompt(input);
    }
  }

  function handlePermissionRequest(classified: { id: unknown; params: unknown }): void {
    const requestKey = String(classified.id);
    const params = classified.params as Record<string, unknown> | undefined;
    const optionList: ApprovalOption[] = normalizePermissionOptions(params?.options);
    if (optionList.length === 0) {
      sendLine(successResponse(classified.id, { outcome: { outcome: "cancelled" } }));
      return;
    }
    const itemId = `acp-perm-${requestKey}`;
    const toolCall = (params?.toolCall ?? {}) as Record<string, unknown>;
    const title = typeof toolCall.title === "string" && toolCall.title.length > 0 ? toolCall.title : "工具权限请求";
    pendingPermissions.set(requestKey, {
      jsonId: classified.id,
      itemId,
      optionIds: new Set(optionList.map((option) => option.id)),
    });
    items.markStarted(itemId);
    const patch: ItemPatch = { requestId: requestKey, title, options: optionList, status: "pending" };
    if (typeof toolCall.kind === "string" && toolCall.kind.length > 0) patch.detail = toolCall.kind;
    emit({ type: "item-start", itemId, kind: "approval", ...patch });
  }

  function onSessionReady(result: unknown, fallbackSessionId: string | undefined): void {
    const record = result as Record<string, unknown> | undefined;
    const readyId = typeof record?.sessionId === "string" && record.sessionId.length > 0 ? record.sessionId : fallbackSessionId;
    if (readyId === undefined || readyId.length === 0) {
      failHandshake("会话响应缺少 sessionId");
      return;
    }
    sessionId = readyId;
    ready = true;
    meta({ sessionRef: sessionId });
    if (typeof options.permissionMode === "string" && options.permissionMode.length > 0) {
      const id = nextId++;
      pendingRequests.set(id, { kind: "other" });
      sendLine(request(id, "session/set_mode", { sessionId, modeId: options.permissionMode }));
    }
    flushPrompts();
  }

  function handleResponse(message: JsonMessage): void {
    const pending = pendingRequests.get(message.id as number);
    pendingRequests.delete(message.id as number);
    const kind = pending?.kind ?? "other";
    const failed = message.error !== undefined && message.error !== null;
    if (kind === "initialize") {
      if (failed) {
        failHandshake(`initialize 失败：${rpcErrorMessage(message.error)}`);
        return;
      }
      if (typeof options.sessionRef === "string" && options.sessionRef.length > 0) {
        const params = { sessionId: options.sessionRef, cwd: options.cwd, mcpServers: [] };
        const id = nextId++;
        pendingRequests.set(id, { kind: "resume", params });
        sendLine(request(id, "session/resume", params));
      } else {
        const id = nextId++;
        pendingRequests.set(id, { kind: "new" });
        sendLine(request(id, "session/new", { cwd: options.cwd, mcpServers: [] }));
      }
      return;
    }
    if (kind === "resume") {
      if (failed) {
        const id = nextId++;
        const params = pending?.params ?? { sessionId: options.sessionRef, cwd: options.cwd, mcpServers: [] };
        pendingRequests.set(id, { kind: "load" });
        sendLine(request(id, "session/load", params));
        return;
      }
      return onSessionReady(message.result, options.sessionRef);
    }
    if (kind === "new" || kind === "load") {
      if (failed) {
        failHandshake(`创建会话失败：${rpcErrorMessage(message.error)}。请新建对话。`);
        return;
      }
      return onSessionReady(message.result, kind === "load" ? options.sessionRef : undefined);
    }
    if (kind === "prompt") {
      if (failed) {
        const reason = rpcErrorMessage(message.error);
        const itemId = `acp-error-${String(nextId++)}`;
        items.startItem(itemId, "error", { text: truncate(`执行失败：${reason}`, 2000), status: "failed" });
        closeTurn("error", truncate(`执行失败：${reason}`, 2000));
        return;
      }
      const result = message.result as Record<string, unknown> | undefined;
      const stopReason = result?.stopReason;
      let status: TurnStatus = "ok";
      let error: string | undefined;
      if (cancelRequested || stopReason === "cancelled") {
        status = "cancelled";
      } else if (stopReason === "refusal") {
        status = "error";
        error = "Agent 拒绝执行该请求";
      }
      closeTurn(status, error);
    }
  }

  function handleNotification(classified: { method: string; params: unknown }): void {
    if (classified.method === "session/update") items.handleSessionUpdate(classified.params ?? {});
  }

  function start(opts: ProtocolStartOptions): void {
    options = opts ?? {};
    nextId = 1;
    ready = false;
    sessionId = undefined;
    turnActive = false;
    cancelRequested = false;
    pendingRequests.clear();
    pendingPrompts.length = 0;
    pendingPermissions.clear();
    items.reset();
    const id = nextId++;
    pendingRequests.set(id, { kind: "initialize" });
    sendLine(
      request(id, "initialize", {
        protocolVersion: 1,
        clientCapabilities: { fs: { readTextFile: false, writeTextFile: false }, terminal: false },
        clientInfo: { name: "dsh-fleet", title: "DSH Fleet", version: PACKAGE_VERSION },
      }),
    );
  }

  function prompt(input: PromptInput): void {
    cancelRequested = false;
    turnActive = true;
    if (ready && sessionId !== undefined) sendPrompt(input);
    else pendingPrompts.push(input);
  }

  function respond(requestId: string, decision: Record<string, unknown>): RespondResult {
    const pending = pendingPermissions.get(String(requestId));
    if (pending === undefined) return { ok: false, error: "未知或已处理的权限请求" };
    const optionId = typeof decision.optionId === "string" ? decision.optionId : "";
    if (optionId === "cancel" && pending.optionIds.size > 0) {
      sendLine(successResponse(pending.jsonId, { outcome: { outcome: "cancelled" } }));
      pendingPermissions.delete(String(requestId));
      emit({ type: "item-final", itemId: pending.itemId, patch: { status: "cancelled" } });
      return { ok: true };
    }
    if (!pending.optionIds.has(optionId)) return { ok: false, error: "无效的权限选项" };
    sendLine(successResponse(pending.jsonId, { outcome: { outcome: "selected", optionId } }));
    pendingPermissions.delete(String(requestId));
    emit({ type: "item-final", itemId: pending.itemId, patch: { status: "resolved", decision: { optionId } } });
    return { ok: true };
  }

  function cancel(): void {
    cancelRequested = true;
    if (sessionId !== undefined) {
      sendLine(notification("session/cancel", { sessionId }));
    }
  }

  function handleLine(line: string): void {
    const message = parseJsonLine(line);
    if (message === undefined) return;
    const classified = classifyMessage(message);
    if (classified.kind === "response") handleResponse(message);
    else if (classified.kind === "notification") handleNotification(classified);
    else if (classified.kind === "request") {
      if (classified.method === "session/request_permission") handlePermissionRequest(classified);
      else sendLine(errorResponse(classified.id, -32601, "method not supported"));
    }
  }

  return { start, prompt, respond, cancel, handleLine };
}
