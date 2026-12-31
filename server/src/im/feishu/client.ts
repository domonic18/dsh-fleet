import { cliFailure } from "./cli.js";
import type { LarkCli } from "./cli.js";

export interface FeishuClient {
  sendText(chatId: string, text: string): Promise<string>;
  updateText(messageId: string, text: string): Promise<void>;
}

const MESSAGE_ID = /^om_[A-Za-z0-9]+$/;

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
    async updateText(messageId, text) {
      if (!MESSAGE_ID.test(messageId)) throw new Error("message_id 不合法");
      const result = await cli.run(
        ["api", "PATCH", `/open-apis/im/v1/messages/${messageId}`, "--as", "bot", `--profile=${profile}`, "--data", "-"],
        { input: JSON.stringify({ content: JSON.stringify({ text }) }) },
      );
      if (result.code !== 0) throw cliFailure("更新消息", result);
    },
  };
}
