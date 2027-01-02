import { describe, expect, it } from "vitest";
import { eventsOf } from "../agents/manager-fixture.js";
import type { TranscriptEvent } from "../agents/types.js";
import { REFUSAL_TEXT } from "./admission.js";
import { CHAT, OWNER, setupIm } from "./im-fixture.js";
import { waitUntil } from "../testing/wait-until.js";

const APPROVAL: TranscriptEvent = {
  type: "item-start",
  itemId: "ap-1",
  kind: "approval",
  requestId: "r1",
  title: "命令执行审批",
  options: [
    { id: "allow", label: "允许", kind: "allow" },
    { id: "deny", label: "拒绝", kind: "deny" },
  ],
  status: "pending",
};

describe("IM 引擎入站", () => {
  it("配对后发指令：消息带 IM 出处，状态与最终答复回到通道", async () => {
    const fx = await setupIm();
    await fx.pair();
    expect(fx.adapter.notices.at(-1)).toContain("已绑定对话");
    expect(fx.service.listBindings()).toMatchObject([{ channel: "fake", chatId: CHAT, conversationId: fx.conversationId, missing: false }]);

    fx.adapter.emit("修一下登录页", { senderName: "张三" });
    await fx.flush();
    const user = eventsOf(fx.ctx, fx.conversationId).find((event) => event.type === "user-message");
    expect(user).toMatchObject({
      text: "修一下登录页",
      origin: "im",
      originDetail: { channel: "fake", senderId: OWNER, senderName: "张三", chatId: CHAT, messageId: "m-2" },
    });
    expect(fx.ctx.calls.at(-1)?.driver.protocol.prompts).toEqual(["修一下登录页"]);
    expect(fx.adapter.statuses).toHaveLength(1);

    fx.emit({ type: "item-start", itemId: "a1", kind: "assistant" });
    fx.emit({ type: "item-final", itemId: "a1", patch: { text: "修好了" } });
    fx.emit({ type: "turn-end", status: "ok" });
    await fx.flush();
    expect(fx.adapter.answers).toEqual(["修好了"]);
    expect(fx.adapter.statuses[0]?.closed).toContain("已完成");
  });

  it("未绑定：提示配对，不产生回合", async () => {
    const fx = await setupIm();
    fx.adapter.emit("你好");
    await fx.flush();
    expect(fx.adapter.notices).toEqual([expect.stringContaining("还没有绑定对话")]);
    expect(fx.ctx.calls).toHaveLength(0);
  });

  it("非文字消息：回「暂不支持」，不产生回合", async () => {
    const fx = await setupIm();
    await fx.pair();
    fx.adapter.emit("[图片]", { type: "image" });
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toBe("暂不支持该类型消息（目前只支持文字），请在 fleet 里发送。");
    expect(fx.ctx.calls).toHaveLength(0);
  });

  it("错误的配对码被拒", async () => {
    const fx = await setupIm();
    fx.adapter.emit("pair 000000");
    await fx.flush();
    expect(fx.adapter.notices).toEqual([expect.stringContaining("配对码无效或已过期")]);
    expect(fx.service.listBindings()).toEqual([]);
  });

  it("非所有者：每小时最多一条拒绝；群消息静默", async () => {
    const fx = await setupIm();
    fx.adapter.emit("你好", { senderId: "ou_stranger" });
    fx.adapter.emit("你好", { senderId: "ou_stranger" });
    fx.adapter.emit("大家好", { chatType: "group" });
    await fx.flush();
    expect(fx.adapter.notices).toEqual([REFUSAL_TEXT]);
    expect(fx.ctx.calls).toHaveLength(0);
  });

  it("绑定时把空权限模式落成安全档位", async () => {
    const fx = await setupIm();
    await fx.pair();
    expect(fx.ctx.store.getConversation(fx.conversationId)?.permissionMode).toBe("default");
  });

  it("提权模式的对话不能配对", async () => {
    const fx = await setupIm();
    await fx.setPermissionMode("bypassPermissions");
    const ticket = await fx.service.beginPair("fake", fx.conversationId);
    expect(ticket.ok).toBe(false);
    if (!ticket.ok) expect(ticket.error).toContain("bypassPermissions");
    expect(fx.service.listBindings()).toEqual([]);
  });

  it("绑定后改成提权模式：发送被拒并提示", async () => {
    const fx = await setupIm();
    await fx.pair();
    await fx.setPermissionMode("bypassPermissions");
    fx.adapter.emit("修一下");
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toContain("bypassPermissions");
    expect(fx.ctx.calls).toHaveLength(0);
  });

  it("通道未连接、通道未知时不能配对", async () => {
    const fx = await setupIm();
    fx.adapter.state = "connecting";
    expect(await fx.service.beginPair("fake", fx.conversationId)).toMatchObject({ ok: false, error: expect.stringContaining("未连接") });
    expect(await fx.service.beginPair("nope", fx.conversationId)).toMatchObject({ ok: false, notFound: true });
    fx.adapter.state = "online";
    expect(await fx.service.beginPair("fake", "no-such-conversation")).toMatchObject({ ok: false, notFound: true });
  });

  it("回合中再发消息：提示排队，续跑时仍带 IM 出处", async () => {
    const fx = await setupIm();
    await fx.pair();
    fx.adapter.emit("第一条");
    await fx.flush();
    fx.adapter.emit("第二条");
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toBe("已排队，当前回合结束后执行。");
    expect(fx.ctx.calls).toHaveLength(1);

    fx.emit({ type: "turn-end", status: "ok" });
    await fx.flush();
    // 同一对话复用同一个驱动进程：续跑的消息进同一个协议
    expect(fx.ctx.calls).toHaveLength(1);
    expect(fx.ctx.calls.at(-1)?.driver.protocol.prompts).toEqual(["第一条", "第二条"]);
    const users = eventsOf(fx.ctx, fx.conversationId).filter((event) => event.type === "user-message");
    expect(users).toHaveLength(2);
    expect(users[1]).toMatchObject({ text: "第二条", origin: "im" });
    expect(fx.adapter.statuses).toHaveLength(2);
  });

  it("审批：通道收到编号选项，回复编号后协议收到 optionId，条目记下应答出处", async () => {
    const fx = await setupIm();
    await fx.pair();
    fx.adapter.emit("跑一下测试");
    await fx.flush();
    fx.emit(APPROVAL);
    await fx.flush();
    expect(fx.adapter.prompts).toEqual([
      { kind: "approval", title: "命令执行审批", options: [{ id: "allow", label: "允许" }, { id: "deny", label: "拒绝" }] },
    ]);

    fx.adapter.emit("1", { senderName: "张三" });
    await fx.flush();
    expect(fx.ctx.calls.at(-1)?.driver.protocol.responses).toEqual([{ id: "r1", decision: { optionId: "allow" } }]);
    expect(fx.adapter.notices.at(-1)).toBe("已应答：允许");
    expect(eventsOf(fx.ctx, fx.conversationId)).toContainEqual({
      type: "item-update",
      itemId: "ap-1",
      patch: { resolvedBy: { channel: "fake", senderId: OWNER, senderName: "张三" } },
    });
  });

  it("审批已在 fleet 里处理：回「已在 fleet 里处理」，不误报成功", async () => {
    const fx = await setupIm();
    await fx.pair();
    fx.adapter.emit("跑一下测试");
    await fx.flush();
    fx.emit(APPROVAL);
    await fx.flush();
    const protocol = fx.ctx.calls.at(-1)?.driver.protocol;
    if (protocol === undefined) throw new Error("没有回合");
    protocol.respond = () => ({ ok: false, error: "未知或已处理的审批请求" });

    fx.adapter.emit("2");
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toContain("已在 fleet 里处理");
    expect(eventsOf(fx.ctx, fx.conversationId).some((event) => event.type === "item-update")).toBe(false);
  });

  it("有待审批时发非编号内容：提示编号并重发选项，不排队", async () => {
    const fx = await setupIm();
    await fx.pair();
    fx.adapter.emit("跑一下测试");
    await fx.flush();
    fx.emit(APPROVAL);
    await fx.flush();

    fx.adapter.emit("顺便改个名");
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toContain("请按提示回复编号");
    expect(fx.adapter.prompts).toHaveLength(2);
    expect(fx.ctx.calls.at(-1)?.driver.protocol.prompts).toEqual(["跑一下测试"]);
  });

  it("多问题提问：提示去 fleet 处理，不排队", async () => {
    const fx = await setupIm();
    await fx.pair();
    fx.adapter.emit("跑一下测试");
    await fx.flush();
    fx.emit({
      type: "item-start",
      itemId: "q1",
      kind: "question",
      requestId: "r9",
      questions: [{ id: "a", question: "一" }, { id: "b", question: "二" }],
      status: "pending",
    });
    await fx.flush();
    fx.adapter.emit("1");
    await fx.flush();
    expect(fx.adapter.prompts).toEqual([]);
    expect(fx.adapter.notices.at(-1)).toContain("请到 fleet 里处理");
  });

  it("停止：取消运行中的回合；空闲时如实告知", async () => {
    const fx = await setupIm();
    await fx.pair();
    fx.adapter.emit("停止");
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toBe("当前没有运行中的回合。");

    fx.adapter.emit("跑一下测试");
    await fx.flush();
    fx.adapter.emit("Stop");
    await fx.flush();
    expect(fx.ctx.calls.at(-1)?.driver.protocol.cancels).toBe(1);
    expect(fx.adapter.notices.at(-1)).toBe("已请求停止。");
  });

  it("fleet 里发起的回合不投影到 IM", async () => {
    const fx = await setupIm();
    await fx.pair();
    await fx.ctx.manager.prompt(fx.conversationId, { text: "web 消息" });
    await fx.flush();
    fx.emit(APPROVAL);
    fx.emit({ type: "item-start", itemId: "a1", kind: "assistant" });
    fx.emit({ type: "item-final", itemId: "a1", patch: { text: "答复" } });
    fx.emit({ type: "turn-end", status: "ok" });
    await fx.flush();
    expect(fx.adapter.prompts).toEqual([]);
    expect(fx.adapter.statuses).toEqual([]);
    expect(fx.adapter.answers).toEqual([]);
  });

  it("对话删除后绑定自动移除", async () => {
    const fx = await setupIm();
    await fx.pair();
    await fx.ctx.manager.deleteConversation(fx.conversationId);
    await fx.flush();
    expect(fx.service.listBindings()).toEqual([]);
    fx.adapter.emit("还在吗");
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toContain("还没有绑定对话");
  });

  it("解绑后不再投影", async () => {
    const fx = await setupIm();
    await fx.pair();
    expect(await fx.service.unbind("fake", fx.conversationId)).toBe(true);
    expect(await fx.service.unbind("fake", fx.conversationId)).toBe(false);
    fx.adapter.emit("你好");
    await fx.flush();
    expect(fx.adapter.notices.at(-1)).toContain("还没有绑定对话");
  });

  it("同一私聊改绑到另一个对话：指令进新对话，旧对话不再被观察", async () => {
    const fx = await setupIm();
    await fx.pair();
    const current = fx.ctx.store.getConversation(fx.conversationId);
    if (current === undefined) throw new Error("对话不存在");
    const created = await fx.ctx.manager.createConversation({ workspaceId: current.workspaceId, agentId: "claude-code" });
    if (!created.ok) throw new Error(created.error);
    const ticket = await fx.service.beginPair("fake", created.conversation.id);
    if (!ticket.ok) throw new Error(ticket.error);
    fx.adapter.emit(`pair ${ticket.code}`);
    await fx.flush();
    expect(fx.service.listBindings()).toMatchObject([{ conversationId: created.conversation.id }]);

    fx.adapter.emit("改绑后的指令");
    await fx.flush();
    expect(fx.ctx.calls.at(-1)?.conversation.id).toBe(created.conversation.id);
    expect(fx.ctx.calls.at(-1)?.driver.protocol.prompts).toEqual(["改绑后的指令"]);
  });

  it("重启后绑定仍在，指令照常进对话", async () => {
    const fx = await setupIm();
    await fx.pair();
    await fx.restart();
    expect(fx.adapter.started).toBe(true);
    expect(fx.service.listBindings()).toHaveLength(1);
    fx.adapter.emit("重启后第一条");
    await waitUntil(() => fx.ctx.calls.some((call) => call.driver.protocol.prompts.includes("重启后第一条")), { description: "重启后首条 IM 指令进入对话" });
    expect(fx.ctx.calls.at(-1)?.driver.protocol.prompts).toEqual(["重启后第一条"]);
  });
});
