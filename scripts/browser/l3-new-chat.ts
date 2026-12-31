import fs from "node:fs";
import type { ConversationRecord } from "../../server/src/agents/types.js";
import { Api, has, nodes, open, clickText, reporter, shot, sleep, until } from "./lib.js";
import { DEMO_WS, ensureWorkspace } from "./flows.js";

// M5 全页新建对话走查（设计图 06）：标题栏 [+] → 主机 / 机器人胶囊 → 留空仅创建 → 选中并删除。
// 手动、永不进 CI；前置：隔离实例已起（见 lib.ts 顶注）
async function main(): Promise<number> {
  fs.mkdirSync(DEMO_WS, { recursive: true });
  const rig = await open();
  const api = new Api();
  const report = reporter("l3-new-chat");
  let failed: number;
  try {
    const workspace = await ensureWorkspace(api);
    await rig.page.reload({ waitUntil: "load" });
    await sleep(2500);
    await rig.page.evaluate(() => (document.querySelector("flt-semantics-placeholder") as HTMLElement | null)?.click());
    await sleep(1500);

    // 语义树随路由重建，标题栏按钮出现后再点
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "新建对话") && node.y < 37), 10_000, "标题栏 [+] 出现");
    await clickText(rig.page, "新建对话", (node) => node.y < 37);
    await until(() => nodes(rig.page), (list) => list.some((node) => has(node, "今天要做什么")), 10_000, "新建对话页");
    let all = await nodes(rig.page);
    report.check("全页新建对话：标题与主机 / 机器人胶囊", all.some((node) => has(node, "今天要做什么")) && all.some((node) => has(node, "这台电脑")));
    await shot(rig.page, "new-chat");

    await clickText(rig.page, "这台电脑");
    all = await nodes(rig.page);
    report.check("主机菜单：添加主机 / 管理主机入口", all.some((node) => has(node, "添加主机")) && all.some((node) => has(node, "管理主机")));
    await shot(rig.page, "new-chat-host-menu");
    await rig.page.keyboard.press("Escape");
    await sleep(500);

    // Agent 目录可用性偶发未就绪时发送钮是禁用的：点后等新对话落库，没落库再点一次
    const before = new Set((await api.state()).conversations.map((item) => item.id));
    let conversation: ConversationRecord | undefined;
    for (let attempt = 1; attempt <= 3 && conversation === undefined; attempt += 1) {
      await clickText(rig.page, "创建对话");
      conversation = await until(
        async () => (await api.state()).conversations.find((item) => item.workspaceId === workspace.id && !before.has(item.id)),
        (item) => item !== undefined,
        3000,
        "对话落库",
      ).catch(() => undefined);
    }
    // 对话落库（API）与退场动画（语义树）不同步：等页真正关闭再断言
    await until(() => nodes(rig.page), (list) => list.every((node) => !has(node, "今天要做什么")), 5000, "新建对话页关闭").catch(() => undefined);
    const stillOpen = (await nodes(rig.page)).some((node) => has(node, "今天要做什么"));
    report.check("留空仅创建：对话落库并选中，未发消息", conversation !== undefined && !stillOpen, conversation === undefined ? "对话未落库" : "页未关闭");
    await shot(rig.page, "new-chat-created");
    if (conversation !== undefined) await api.post("/api/agents/conversation/delete", { conversationId: conversation.id });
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
