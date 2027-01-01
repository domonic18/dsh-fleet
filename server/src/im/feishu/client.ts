import { cliFailure } from "./cli.js";
import type { LarkCli } from "./cli.js";

export interface FeishuClient {
  sendText(chatId: string, text: string): Promise<string>;
  sendCard(chatId: string, text: string): Promise<string>;
  updateCard(messageId: string, text: string): Promise<void>;
}

const MESSAGE_ID = /^om_[A-Za-z0-9]+$/;

// WP0 实测：PATCH /im/v1/messages 只接受 interactive 卡片（text / post 都返回 230001），
// 需要原地更新的状态消息必须发卡片；最终答复等一次性消息仍走纯文本
export function statusCard(text: string): string {
  return JSON.stringify({ config: { wide_screen_mode: true }, elements: [{ tag: "div", text: { tag: "lark_md", content: text } }] });
}

export function parseMessageId(stdout: string): string | undefined {
  try {
    const parsed: unknown = JSON.parse(stdout);
    const record = parsed as { data?: { message_id?: unknown }; message_id?: unknown };
    const id = record?.data?.message_id ?? record?.message_id;
    if (typeof id === "string" && MESSAGE_ID.test(id)) return id;
  } catch {
    /* 走兜底正则 */
  }
  return stdout.match(/om_[A-Za-z0-9]+/)?.[0];
}

export function createFeishuClient(cli: LarkCli, profile: string): FeishuClient {
  return {
    async sendText(chatId, text) {
      const result = await cli.run(["im", "+messages-send", "--as", "bot", `--profile=${profile}`, `--chat-id=${chatId}`, `--text=${text}`]);
      if (result.code !== 0) throw cliFailure("发送消息", result);
      const messageId = parseMessageId(result.stdout);
      if (messageId === undefined) throw new Error(`发送消息失败：响应里没有 message_id（${result.stdout.slice(0, 120)}）`);
      return messageId;
    },
    async sendCard(chatId, text) {
      const result = await cli.run(
        ["api", "POST", "/open-apis/im/v1/messages", "--params", JSON.stringify({ receive_id_type: "chat_id" }), "--as", "bot", `--profile=${profile}`, "--data", "-"],
        { input: JSON.stringify({ receive_id: chatId, msg_type: "interactive", content: statusCard(text) }) },
      );
      if (result.code !== 0) throw cliFailure("发送状态卡片", result);
      const messageId = parseMessageId(result.stdout);
      if (messageId === undefined) throw new Error(`发送状态卡片失败：响应里没有 message_id（${result.stdout.slice(0, 120)}）`);
      return messageId;
    },
    async updateCard(messageId, text) {
      if (!MESSAGE_ID.test(messageId)) throw new Error("message_id 不合法");
      const result = await cli.run(
        ["api", "PATCH", `/open-apis/im/v1/messages/${messageId}`, "--as", "bot", `--profile=${profile}`, "--data", "-"],
        { input: JSON.stringify({ content: statusCard(text) }) },
      );
      if (result.code !== 0) throw cliFailure("更新状态卡片", result);
    },
  };
}

export function parseBotName(stdout: string): string | undefined {
  try {
    const parsed = JSON.parse(stdout) as { bot?: { app_name?: unknown; name?: unknown }; data?: { bot?: { app_name?: unknown } } };
    const raw = parsed.bot?.app_name ?? parsed.data?.bot?.app_name ?? parsed.bot?.name;
    if (typeof raw === "string" && raw.trim().length > 0) return raw.trim();
  } catch {
    /* 非 JSON 忽略 */
  }
  return undefined;
}

// 选已有应用时 poll 只回 client_id/secret 不回机器人名；查不到时由调用方回落默认名，不阻塞连接
export async function fetchBotName(cli: LarkCli, profile: string): Promise<string | undefined> {
  try {
    const result = await cli.run(["api", "GET", "/open-apis/bot/v3/info", "--as", "bot", `--profile=${profile}`]);
    if (result.code !== 0) return undefined;
    return parseBotName(result.stdout);
  } catch {
    return undefined;
  }
}
