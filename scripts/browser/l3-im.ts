import fs from "node:fs";
import type { ChannelStatus } from "../../server/src/im/types.js";
import { Api, has, load, nodes, open, clickText, reporter, shot, sleep, until, type Rig } from "./lib.js";
import { DEMO_WS, ensureWorkspace } from "./flows.js";

// 已选中则标题栏直接有「对话操作」；否则在会话列里点标题行选中（行几何同 l3-workbench.conversationRow）
async function selectConversation(page: Rig["page"]): Promise<void> {
  if ((await nodes(page)).some((node) => has(node, "对话操作"))) return;
  await clickText(page, "L3 IM 走查", (node) => node.x >= 241 && node.x < 510 && node.h < 80);
  await sleep(400);
}

// M6 WP3 零凭据走查（真机扫码 / 私聊回合在 WP4 另跑）：设置 › IM 通道连接器行、对话 ⋯ 菜单的绑定入口、
// 通道未连接与提权模式的拒绝理由。手动、永不进 CI；前置：隔离实例已起（见 lib.ts 顶注），app 已 build。
async function main(): Promise<number> {
  fs.mkdirSync(DEMO_WS, { recursive: true });
  const rig = await open();
  const api = new Api();
  const report = reporter("l3-im");
  let failed: number;
  try {
    const channels = await api.get<{ ok: boolean; channels: ChannelStatus[] }>("/api/im/channels");
    report.check("通道目录含飞书且未配置", channels.ok && channels.channels.some((channel) => channel.id === "feishu" && channel.state === "unconfigured"));
    const denied = await api.post<{ ok: boolean; error?: string }>("/api/im/bindings/create", { conversationId: "any", channel: "feishu" });
    report.check("通道未连接时配对被拒并说明原因", denied.ok === false && (denied.error ?? "").includes("未连接"));

    const workspace = await ensureWorkspace(api);
    const created = await api.post<{ conversation?: { id: string } }>("/api/agents/conversation/create", { workspaceId: workspace.id, agentId: "claude-code" });
    const conversationId = created.conversation?.id;
    if (conversationId === undefined) throw new Error("对话未创建");
    // 空标题 + idle 的对话被当作空草稿不进列表（list_rules.isEmptyDraft），先改名让它成为可见会话行
    await api.post("/api/agents/conversation/rename", { conversationId, title: "L3 IM 走查" });

    // 设置 › IM 通道
    await clickText(rig.page, "设置", (node) => node.x < 60);
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "IM 通道")), 10_000, "设置分区里的 IM 通道入口");
    await clickText(rig.page, "IM 通道", (node) => node.x < 260);
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "扫码新建或选已有飞书机器人")), 10_000, "连接器行出现");
    let all = await nodes(rig.page);
    report.check("设置 › IM 通道：连接器行与「连接」", all.some((node) => has(node, "扫码新建或选已有飞书机器人")) && all.some((node) => has(node, "连接")));
    await shot(rig.page, "im-section");

    // 对话 ⋯ 菜单 → 绑定飞书（未连接：说明原因，不给配对码）。
    // API 建的对话要刷新才进列表；会话列可能收起，且没选中对话时标题栏没有「对话操作」，先点会话行选中
    await load(rig.page);
    if ((await nodes(rig.page)).some((node) => node.text === "展开会话列表")) {
      await clickText(rig.page, "展开会话列表");
      await sleep(400);
    }
    await selectConversation(rig.page);
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "对话操作")), 10_000, "对话操作菜单出现");
    await clickText(rig.page, "对话操作");
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "绑定飞书")), 5000, "菜单里的绑定飞书");
    all = await nodes(rig.page);
    report.check("对话菜单含「绑定飞书」", all.some((node) => has(node, "绑定飞书")));
    await clickText(rig.page, "绑定飞书");
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "飞书通道还没连接")), 5000, "未连接说明");
    all = await nodes(rig.page);
    report.check("未连接：说明原因并提供「去设置连接」", all.some((node) => has(node, "飞书通道还没连接")) && all.some((node) => has(node, "去设置连接")));
    report.check("未连接：不生成配对码", all.every((node) => !has(node, "pair ")));
    await shot(rig.page, "im-pair-unconfigured");

    await clickText(rig.page, "去设置连接");
    await sleep(800);
    all = await nodes(rig.page);
    report.check("「去设置连接」跳回设置 › IM 通道", all.some((node) => has(node, "扫码新建或选已有飞书机器人")));

    // 提权模式的对话：同样给原因，不给配对码
    await api.post("/api/agents/conversation/configure", { conversationId, permissionMode: "bypassPermissions" });
    await load(rig.page);
    await selectConversation(rig.page);
    await clickText(rig.page, "对话操作");
    await clickText(rig.page, "绑定飞书");
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "IM 通道不允许绑定或发指令")), 5000, "提权模式说明");
    all = await nodes(rig.page);
    report.check("提权模式：说明不能绑定", all.some((node) => has(node, "IM 通道不允许绑定或发指令")));
    await shot(rig.page, "im-pair-bypass");

    await api.post("/api/agents/conversation/delete", { conversationId });
  } catch (error) {
    console.log("SCENARIO ERROR", String(error).slice(0, 400));
    report.check("场景执行无异常", false);
  } finally {
    failed = await report.done(rig);
    await rig.browser.close();
  }
  return failed;
}

process.exitCode = await main();
