import type { DshClient } from "../dsh-client/client.js";
import { DshRpcError } from "../dsh-client/envelope.js";
import type { DshBridge } from "./dsh-bridge.js";
import { HttpError } from "./errors.js";

// 宿主错误码 → HTTP 状态与中文文案；message 缺省时剥掉 "code: " 前缀透传宿主消息，未登记的按 502 透传
const RPC_ERRORS: Record<string, { status: number; message?: string }> = {
  "session/not-found": { status: 404, message: "会话不存在" },
  "session/title-invalid": { status: 400, message: "标题不能为空" },
  "workspace/session-active": { status: 409, message: "会话运行中，无法归档" },
  "session/queue-item-not-found": { status: 404, message: "排队消息不存在" },
  "gateway/bad-request": { status: 400 },
  "settings/conflict": { status: 409, message: "配置已被其他窗口修改，请刷新后重试" },
  "settings/rejected": { status: 400 },
  "client/timeout": { status: 504, message: "dsh 引擎响应超时，请稍后重试" },
};

export function toHttpError(error: DshRpcError): HttpError {
  if (error.code === "gateway/internal" && /unknown server/.test(error.message)) {
    return new HttpError(404, "MCP 服务器不存在", { cause: error });
  }
  const known = RPC_ERRORS[error.code];
  if (known === undefined) return new HttpError(502, error.message, { cause: error });
  const message = known.message ?? error.message.slice(`${error.code}: `.length);
  return new HttpError(known.status, message, { cause: error });
}

export async function manage<T>(run: () => Promise<T>): Promise<T> {
  try {
    return await run();
  } catch (error) {
    if (error instanceof HttpError) throw error;
    if (error instanceof DshRpcError) throw toHttpError(error);
    throw error;
  }
}

export function rpc<T>(bridge: DshBridge, run: (client: DshClient) => Promise<T>): Promise<T> {
  return manage(async () => run(await bridge.client()));
}
