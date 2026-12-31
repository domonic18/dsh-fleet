import { describe, expect, it } from "vitest";
import { renderPrompt } from "./render.js";

describe("待应答请求的文字渲染", () => {
  it("审批：标题 + 详情 + 编号选项 + 应答提示", () => {
    expect(
      renderPrompt({
        kind: "approval",
        title: "命令执行审批",
        detail: "npm test",
        options: [
          { id: "allow", label: "允许" },
          { id: "deny", label: "拒绝" },
        ],
      }),
    ).toBe("【审批】命令执行审批\nnpm test\n1. 允许\n2. 拒绝\n回复编号应答，或发送「停止」结束回合。");
  });

  it("提问：有选项时认编号，也接受直接输入；无选项时直接回复答案", () => {
    expect(renderPrompt({ kind: "question", title: "用哪个方案？", options: [{ id: "A", label: "A" }] })).toBe(
      "【提问】用哪个方案？\n1. A\n回复编号或直接输入答案，或发送「停止」结束回合。",
    );
    expect(renderPrompt({ kind: "question", title: "改哪些文件？", options: [] })).toBe("【提问】改哪些文件？\n直接回复答案，或发送「停止」结束回合。");
  });
});
