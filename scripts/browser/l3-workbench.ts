import fs from "node:fs";
import path from "node:path";
import type { ConversationRecord, WorkspaceRecord } from "../../server/src/agents/types.js";
import { Api, clickText, has, inTitleBar, load, nodes, open, reporter, type Rig, type SemNode, shot, sleep, smallest, typeIntoField, until } from "./lib.js";
import { composer, ensureWorkspace, lastTurnEnd } from "./flows.js";

// 工作台外壳的浏览器 L3（手动跑，永不进 CI）：侧栏开合与持久化、会话列、未读、搜索筛选、设置页、窄屏
// 依赖 l3-claude 留下的对话（至少一个有内容的 Claude Code 对话）；「未读」用例会真的发一条消息
const DEMO_WS_2 = "/tmp/fleet-l3/demo-ws-2";
const SECTIONS = ["Agent", "模型与 API", "MCP", "技能", "外观", "关于"];
const FOCUS_ROUNDS = 15;
const report = reporter("l3-workbench");
const api = new Api();

// 步骤失败不中断后续步骤；留一张现场截图便于事后定位
let failed = 0;
async function step(page: Rig["page"], name: string, run: () => Promise<void>): Promise<void> {
  try {
    await run();
  } catch (error) {
    await shot(page, `l3-workbench-fail-${String(++failed)}`);
    report.check(`${name}：流程中断`, false, error instanceof Error ? error.message : String(error));
  }
}

const pref = (rig: Rig, key: string): Promise<string | null> => rig.page.evaluate((name: string) => localStorage.getItem(name), key);
// 机器人行按几何找：选中或悬停时行尾的菜单钮进了语义树，行本身变成 group（内容挂在 label 上）；否则是单个 button
const botRows = (list: SemNode[]): SemNode[] =>
  list.filter((node) => node.x >= 41 && node.x < 60 && node.w >= 180 && node.w <= 200 && node.h >= 50 && node.h <= 66 && node.y > 130);
// 机器人行的首行是名称（demo-ws 与 demo-ws-2 前缀相同，不能按子串找）
const firstLine = (node: SemNode): string => (node.label || node.text).split("\n")[0]?.trim() ?? "";
const botRow = (list: SemNode[], name: string): SemNode | undefined => botRows(list).find((node) => firstLine(node) === name);
const conversationRow = (list: SemNode[], fragment: string): boolean => list.some((node) => node.x >= 241 && node.x < 510 && node.h < 80 && has(node, fragment));

async function openDeleteDialog(rig: Rig): Promise<void> {
  await clickText(rig.page, "对话操作", inTitleBar);
  await sleep(600);
  await clickText(rig.page, "删除对话", (node) => node.role === "menuitem");
  await sleep(600);
  await clickText(rig.page, "删除", (node) => node.w < 140 && node.h < 60);
}

async function prepareSecondWorkspace(): Promise<WorkspaceRecord> {
  fs.mkdirSync(DEMO_WS_2, { recursive: true });
  fs.writeFileSync(path.join(DEMO_WS_2, "README.md"), "# demo-ws-2\n");
  return ensureWorkspace(api, DEMO_WS_2);
}

async function run(rig: Rig, workspace: WorkspaceRecord, second: WorkspaceRecord): Promise<number> {
  const { page } = rig;

  await step(page, "侧栏开合与持久化", async () => {
    await clickText(page, "展开会话列表");
    await until(() => nodes(page), (list) => conversationRow(list, "Claude Code") && list.some((node) => node.text === "收起会话列表"), 10_000, "会话列展开");
    report.check("会话列展开：列出该机器人的会话、偏好落盘", (await pref(rig, "fleet.conversationColumnCollapsed")) === "0");
    await load(page);
    report.check("刷新后会话列保持展开", (await nodes(page)).some((node) => node.text === "收起会话列表"));
    await clickText(page, "收起会话列表");
    report.check(
      "收起会话列：回到展开钮、偏好落盘",
      (await nodes(page)).some((node) => node.text === "展开会话列表") && (await pref(rig, "fleet.conversationColumnCollapsed")) === "1",
    );
    await clickText(page, "收起侧栏", inTitleBar);
    report.check("收起主侧栏：机器人列隐藏、偏好落盘", !(await nodes(page)).some((node) => has(node, "机器人 ·")) && (await pref(rig, "fleet.sidebarCollapsed")) === "1");
    await load(page);
    report.check("刷新后主侧栏保持收起", !(await nodes(page)).some((node) => has(node, "机器人 ·")));
    await clickText(page, "展开侧栏", inTitleBar);
    await until(() => nodes(page), (list) => botRow(list, workspace.name) !== undefined, 10_000, "机器人列回来");
    report.check("展开主侧栏：机器人列回来", true);
    await clickText(page, "关闭详情面板", inTitleBar);
    const closed = async (): Promise<boolean> => !(await nodes(page)).some((node) => inTitleBar(node) && node.text === "对话详情");
    report.check("关闭详情面板：头部面板段消失、偏好落盘", await closed(), `pref=${String(await pref(rig, "fleet.detailPanelOpen"))}`);
    await load(page);
    report.check("刷新后详情面板保持关闭", await closed());
    await clickText(page, "对话详情面板", inTitleBar);
    report.check("重新打开详情面板：头部面板段回来", !(await closed()));
  });

  await step(page, "会话行菜单：重命名、置顶、删除与撤销", async () => {
    await clickText(page, "展开会话列表");
    await clickText(page, "新建对话", (node) => node.x > 241 && node.x < 510);
    await sleep(700);
    await clickText(page, "创建", (node) => node.w < 200 && node.h < 60);
    const draft = await until(() => api.state(), (state) => state.conversations.some((record) => record.title === ""), 10_000, "对话创建落库");
    const created = draft.conversations.find((record) => record.title === "");
    if (created === undefined) throw new Error("没找到新建的对话");
    const record = async (): Promise<ConversationRecord | undefined> => (await api.state()).conversations.find((item) => item.id === created.id);

    await clickText(page, "对话操作", inTitleBar);
    await sleep(600);
    await clickText(page, "重命名", (node) => node.role === "menuitem");
    await page.locator('input[aria-label="标题"]').fill("L3 回归对话");
    await clickText(page, "保存", (node) => node.w < 120 && node.h < 60);
    await until(record, (item) => item?.title === "L3 回归对话", 10_000, "重命名落库");
    report.check("标题栏菜单重命名：落库且标题栏更新", (await nodes(page)).some((node) => inTitleBar(node) && has(node, "L3 回归对话")));

    const rowMenu = smallest(await nodes(page), (node) => node.text === "对话操作" && node.x > 241 && node.x < 510);
    if (rowMenu === undefined) throw new Error("会话行没有操作菜单");
    await page.mouse.click(rowMenu.x + rowMenu.w / 2, rowMenu.y + rowMenu.h / 2);
    await sleep(600);
    await clickText(page, "置顶", (node) => node.role === "menuitem");
    await until(record, (item) => item?.pinned === true, 10_000, "置顶落库");
    const top = await firstRow(page);
    report.check("会话行菜单置顶：落库且排在会话列最前", conversationRow(await nodes(page), "L3 回归对话") && top !== undefined && has(top, "L3 回归对话"));

    await openDeleteDialog(rig);
    await until(() => api.state(), (state) => !state.conversations.some((item) => item.id === created.id), 10_000, "软删落库");
    report.check("删除：提示条带「撤销」", (await nodes(page)).some((node) => node.text === "撤销"));
    await clickText(page, "撤销");
    await until(record, (item) => item !== undefined, 10_000, "撤销恢复");
    report.check("撤销删除：记录恢复并重新选中", (await nodes(page)).some((node) => inTitleBar(node) && has(node, "L3 回归对话")));

    await openDeleteDialog(rig);
    await sleep(6500);
    report.check("不撤销：对话从列表消失", (await record()) === undefined);
    await clickText(page, "收起会话列表");
  });

  await step(page, "未读", async () => {
    // 这个机器人只留本轮新建的一条对话：未读角标数的是没打开过的对话，上一轮残留会让断言对不上
    for (const record of (await api.state()).conversations.filter((item) => item.workspaceId === second.id)) {
      await api.post("/api/agents/conversation/delete", { conversationId: record.id });
    }
    const created = await api.post<{ conversation?: ConversationRecord; error?: string }>("/api/agents/conversation/create", {
      workspaceId: second.id,
      agentId: "claude-code",
    });
    if (created.conversation === undefined) throw new Error(`对话未创建：${created.error ?? ""}`);
    const other = created.conversation;
    await api.post("/api/agents/conversation/prompt", { conversationId: other.id, text: "用一句话介绍你自己。" });
    // 页面只在有动作或运行中轮询时才重拉目录：API 侧新建的机器人要刷新后才出现在侧栏
    await load(page);
    const unread = (list: SemNode[]): boolean => {
      const row = botRow(list, second.name);
      return row !== undefined && has(row, "未读");
    };
    await until(() => nodes(page), unread, 150_000, "另一机器人的回合结束并出现未读");
    const finished = await api.snapshot(other.id);
    report.check("别的机器人回合结束：行上出现未读角标", finished.conversation.status !== "running" && lastTurnEnd(finished)?.status === "ok");
    await shot(page, "l3-workbench-01-unread");
    const row = botRow(await nodes(page), second.name);
    if (row === undefined) throw new Error("找不到第二个机器人的行");
    await page.mouse.click(row.x + 60, row.y + row.h / 2);
    await until(() => nodes(page), (list) => !unread(list), 10_000, "未读消失");
    const seen = (await api.snapshot(other.id)).conversation;
    report.check("打开该机器人：未读角标消失（markSeen）", seen.lastSeenAt !== undefined && seen.lastSeenAt >= seen.updatedAt, `${String(seen.lastSeenAt)} / ${seen.updatedAt}`);
  });

  await step(page, "搜索与筛选", async () => {
    const search = page.locator('input[aria-label="搜索机器人"]');
    const only = (list: SemNode[], name: string): boolean => botRows(list).length === 1 && botRow(list, name) !== undefined;
    await typeIntoField(page, search, second.name);
    await until(() => nodes(page), (list) => only(list, second.name), 8000, "搜索过滤");
    report.check("搜索框只留匹配的机器人", only(await nodes(page), second.name));
    await clickText(page, "清除搜索", (node) => node.x < 245);
    await until(() => nodes(page), (list) => botRows(list).length >= 2, 8000, "清空搜索");
    const state = await api.state();
    const target = state.conversations.find((record) => record.workspaceId === workspace.id && record.status === "idle" && record.title.length > 0);
    if (target === undefined) throw new Error("没有可用于运行中筛选的对话");
    // 模型几秒就答完，靠回合耗时撑不住「运行中」筛选：发一条要审批的命令，回合挂在待确认上稳定处于 running
    const accepted = await api.post<{ ok?: boolean; error?: string }>("/api/agents/conversation/prompt", {
      conversationId: target.id,
      text: "运行 shell 命令 `echo filter > l3-filter.txt`，然后告诉我完成了。",
    });
    if (accepted.ok !== true) throw new Error(`筛选用的回合没发出去：${String(accepted.error)}`);
    // 页面只在有动作或已知有回合在跑时才重拉目录：API 侧起的回合要刷新一次才进状态栏计数
    await load(page);
    await until(() => nodes(page), (list) => list.some((node) => node.y > 860 && node.text === "运行中 1"), 20_000, "状态栏运行中 1");
    await clickText(page, "运行中", (node) => node.text === "运行中" && node.y < 140);
    // 点按到语义树反映筛选结果隔着几帧，轮询等它收敛再断言
    await until(() => nodes(page), (list) => only(list, workspace.name), 8000, "运行中筛选生效").catch(() => undefined);
    const filtered = await nodes(page);
    report.check("筛选「运行中」只留有回合在跑的机器人", only(filtered, workspace.name), botRows(filtered).map(firstLine).join(","));
    await clickText(page, "全部", (node) => node.text === "全部" && node.y < 140);
    await until(() => nodes(page), (list) => botRows(list).length >= 2, 8000, "全部筛选生效");
    await api.post("/api/agents/conversation/cancel", { conversationId: target.id });
    await until(() => api.snapshot(target.id), (snapshot) => snapshot.conversation.status !== "running", 30_000, "筛选用的回合结束");
  });

  await step(page, "输入框焦点保持", async () => {
    // 语义树开着时点可点控件会抢走输入框的 DOM 焦点，引擎的异步收尾与下一帧的焦点归还赛跑，输了就再也打不进字
    // （见 client/browser_text_focus_web.dart）：单轮约一成概率，连跑 FOCUS_ROUNDS 轮「点 tab → 点文件 → 关预览 → 打字」
    await clickText(page, workspace.name, (node) => node.x < 245 && node.y > 60 && node.h < 90);
    const box = composer(rig);
    const empty = (): Promise<boolean> => box.count().then((count) => count === 1);
    await until(empty, Boolean, 10_000, "输入区就绪");
    await typeIntoField(page, box, "焦点保持探针");
    await page.keyboard.press("ControlOrMeta+a");
    await page.keyboard.press("Backspace");
    let kept = 0;
    for (let round = 0; round < FOCUS_ROUNDS; round++) {
      await clickText(page, "文件", (node) => node.x > 1000 && node.h < 40 && node.text === "文件");
      await clickText(page, "README.md", (node) => node.x > 1000 && node.h < 40);
      await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && node.text === "关闭预览"), 10_000, "预览打开");
      await clickText(page, "关闭预览", inTitleBar);
      await until(() => nodes(page), (list) => !list.some((node) => inTitleBar(node) && node.text === "关闭预览"), 10_000, "预览关闭");
      await typeIntoField(page, box, "焦点保持探针");
      await page.keyboard.press("ControlOrMeta+a");
      await page.keyboard.press("Backspace");
      kept++;
      await until(empty, (found) => found, 4000, `第 ${String(round + 1)} 轮输入框清空`);
    }
    report.check(`输入框有焦点时连点 ${String(FOCUS_ROUNDS)} 轮「文件 tab → 文件行 → 关闭预览」后仍能打字`, kept === FOCUS_ROUNDS);
  });

  await step(page, "设置页", async () => {
    await clickText(page, "设置", (node) => node.x < 40 && node.y > 800);
    for (const section of SECTIONS) {
      await clickText(page, section, (node) => node.x >= 40 && node.x < 310 && node.h < 60);
      const shown = await nodes(page);
      const failed = shown.some((node) => has(node, "加载失败") || has(node, "读取失败"));
      report.check(`设置页「${section}」可打开、无加载失败`, shown.some((node) => node.x > 320 && node.y < 120 && has(node, section)) && !failed);
    }
    await shot(page, "l3-workbench-02-settings-about");
    await clickText(page, "工作台", (node) => node.x < 40 && node.y < 80);
    report.check("图标栏回到工作台", (await nodes(page)).some((node) => inTitleBar(node) && node.text === "新建对话"));
  });

  await step(page, "窄屏", async () => {
    const docked = async (): Promise<boolean> => (await nodes(page)).some((node) => inTitleBar(node) && node.text === "对话详情");
    await page.setViewportSize({ width: 1100, height: 800 });
    await sleep(900);
    report.check("1100 宽：详情面板自动隐藏（页面区不足 1100）", !(await docked()));
    await page.setViewportSize({ width: 1600, height: 900 });
    await sleep(900);
    report.check("恢复宽度：详情面板回来", await docked());
  });

  return report.done(rig);
}

// 会话列最上面一行（选中草稿 → 置顶 → 其余）
async function firstRow(page: Rig["page"]): Promise<SemNode | undefined> {
  return (await nodes(page)).filter((node) => node.x >= 241 && node.x < 510 && node.h < 80 && node.y > 60 && node.role === "button").sort((a, b) => a.y - b.y)[0];
}

async function main(): Promise<number> {
  const workspace = await ensureWorkspace(api);
  if ((await api.state()).conversations.every((record) => record.title.length === 0)) {
    throw new Error("没有有内容的对话：先跑 l3-claude");
  }
  const second = await prepareSecondWorkspace();
  const rig = await open();
  try {
    return await run(rig, workspace, second);
  } finally {
    await rig.browser.close();
  }
}

main().then(
  (code) => process.exit(code),
  (error: unknown) => {
    console.error(error);
    process.exit(1);
  },
);
