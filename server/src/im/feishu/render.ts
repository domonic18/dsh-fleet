import type { PromptView } from "../types.js";

// 待应答请求的文字形态：lark-cli 收不到卡片按钮回调（事件总线没有 card.action.trigger），只能编号应答
export function renderPrompt(prompt: PromptView): string {
  const lines = [prompt.kind === "approval" ? `【审批】${prompt.title}` : `【提问】${prompt.title}`];
  if (prompt.detail !== undefined && prompt.detail.length > 0) lines.push(prompt.detail);
  prompt.options.forEach((option, index) => {
    lines.push(`${String(index + 1)}. ${option.label}`);
  });
  if (prompt.kind === "approval") lines.push("回复编号应答，或发送「停止」结束回合。");
  else if (prompt.options.length > 0) lines.push("回复编号或直接输入答案，或发送「停止」结束回合。");
  else lines.push("直接回复答案，或发送「停止」结束回合。");
  return lines.join("\n");
}
