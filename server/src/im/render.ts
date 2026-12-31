import { firstLine, truncate } from "../agents/text.js";
import type { TurnStatus } from "../agents/types.js";

export const STATUS_MAX = 120;

const ANSWER_TAIL = "\n…（内容过长已截断，全文见 fleet）";

// 状态行只取工具名与标题：不带 input / output / diff，命令参数与输出不进 IM
export function statusLine(toolName: unknown, title: unknown): string {
  const name = firstLine(toolName, 60);
  if (name.length === 0) return "处理中…";
  const detail = firstLine(title, 60);
  if (detail.length === 0 || detail === name) return truncate(`正在执行 ${name}`, STATUS_MAX);
  return truncate(`正在执行 ${name}：${detail}`, STATUS_MAX);
}

export function turnSummary(status: TurnStatus, tools: number, durationMs: number): string {
  const seconds = Math.max(1, Math.round(durationMs / 1000));
  const head = status === "ok" ? "已完成" : status === "cancelled" ? "已取消" : "失败";
  return tools > 0 ? `${head} · ${tools} 个工具调用 · ${seconds} 秒` : `${head} · ${seconds} 秒`;
}

export function clipText(text: string, maxBytes: number): string {
  if (Buffer.byteLength(text, "utf8") <= maxBytes) return text;
  const budget = Math.max(0, maxBytes - Buffer.byteLength(ANSWER_TAIL, "utf8"));
  // 按字符累加字节数：不把一个多字节字符切成两半
  let kept = "";
  let bytes = 0;
  for (const char of text) {
    const size = Buffer.byteLength(char, "utf8");
    if (bytes + size > budget) break;
    kept += char;
    bytes += size;
  }
  return kept + ANSWER_TAIL;
}
