import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import type { WorkspaceRecord } from "../../server/src/agents/types.js";
import { Api, clickText, has, inTitleBar, load, nodes, open, reporter, shot, sleep, smallest, until, type Rig, type SemNode } from "./lib.js";
import { ensureWorkspace } from "./flows.js";
import {
  assistantText,
  approvals,
  cwd,
  dshComposer,
  lastTurnStatus,
  permission,
  queue,
  readSnapshot,
  send,
  stop,
  toolCalls,
  turnEnds,
  turnStarts,
  userTexts,
  waitRunning,
  waitTurnEnd,
  type DshSnapshot,
} from "./dsh-flows.js";

// DSH 会话的浏览器 L3（手动跑，永不进 CI）：新建 → 发消息 → 工具写文件 → 排队 → 停止重试 → 技能 / 权限 / 模型 → 重命名 / 置顶 / 归档撤销 → 刷新
// 前置：隔离实例已起（见 lib.ts 顶注）且本机 dsh 引擎已配好模型。会真的调用模型、真的改 DSH_WS 里的文件
const DSH_WS = process.env.DSH_WS ?? "/tmp/fleet-l3/dsh-ws";
const INTRO = "用一句话介绍你自己。";
const WRITE_FILE = "在当前目录新建 dsh-out.md，内容为一行 hello dsh，然后告诉我完成了。";
const ESSAY = "写一篇约 500 字的短文，介绍终端模拟器的历史，直接输出正文，不要向我提问。";
const QUEUED = "这是排队的一条消息，回复「收到」两个字即可。";
const LONG_ESSAY = "写一篇 2000 字的长文，介绍操作系统内核的发展史，直接输出正文，不要向我提问。";

interface SessionItem {
  sessionId: string;
  cwd?: string;
  title?: string | null;
  pinned?: boolean;
}

const report = reporter("l3-dsh");
const api = new Api();

// 步骤失败不中断后续步骤；留一张现场截图便于事后定位
let failed = 0;
async function step(page: Rig["page"], name: string, run: () => Promise<void>): Promise<void> {
  try {
    await run();
  } catch (error) {
    await shot(page, `l3-dsh-fail-${String(++failed)}`);
    report.check(`${name}：流程中断`, false, error instanceof Error ? error.message : String(error));
  }
}

const listed = (): Promise<SessionItem[]> => api.get<{ sessions: SessionItem[] }>("/api/dsh/sessions").then((result) => result.sessions);
const inSessionColumn = (node: SemNode): boolean => node.x >= 241 && node.x < 510 && node.y > 40 && node.h < 80;
const rowMenu = (list: SemNode[]): SemNode | undefined => smallest(list, (node) => node.text === "会话操作" && inSessionColumn(node) && node.y > 60);

async function openRowMenu(rig: Rig): Promise<void> {
  const menu = rowMenu(await nodes(rig.page));
  if (menu === undefined) throw new Error("会话列里找不到该会话的操作菜单");
  await rig.page.mouse.click(menu.x + menu.w / 2, menu.y + menu.h / 2);
  await sleep(600);
}

async function prepareWorkspace(): Promise<WorkspaceRecord> {
  fs.mkdirSync(DSH_WS, { recursive: true });
  if (!fs.existsSync(path.join(DSH_WS, "README.md"))) fs.writeFileSync(path.join(DSH_WS, "README.md"), "# dsh-ws\n");
  if (!fs.existsSync(path.join(DSH_WS, ".git"))) {
    execFileSync("git", ["init", "-q", DSH_WS]);
    execFileSync("git", ["-C", DSH_WS, "add", "."]);
    execFileSync("git", ["-C", DSH_WS, "-c", "user.name=fleet-l3", "-c", "user.email=fleet-l3@example.invalid", "commit", "-q", "-m", "init"]);
  }
  fs.rmSync(path.join(DSH_WS, "dsh-out.md"), { force: true });
  return ensureWorkspace(api, DSH_WS);
}

async function run(rig: Rig, workspace: WorkspaceRecord): Promise<number> {
  const { page } = rig;
  let sessionId = "";
  const realWs = fs.realpathSync(DSH_WS);
  const snapshot = (): Promise<DshSnapshot> => readSnapshot(sessionId);

  await step(page, "新建 DSH 会话", async () => {
    const before = new Set((await listed()).map((item) => item.sessionId));
    await clickText(page, "新建对话", inTitleBar);
    await sleep(700);
    await clickText(page, "机器人", (node) => node.w > 300 && node.h < 70);
    await sleep(900);
    const bots = (await nodes(page)).filter((node) => node.role === "menuitem" && node.label.trim() === workspace.name);
    const bot = bots.at(0);
    if (bot === undefined) throw new Error(`机器人下拉里没有「${workspace.name}」`);
    await page.mouse.click(bot.x + bot.w / 2, bot.y + bot.h / 2);
    await sleep(700);
    await clickText(page, "Claude Code", (node) => node.w > 300 && node.h < 70);
    await sleep(900);
    await clickText(page, "DSH", (node) => node.role === "menuitem" && (node.label.trim() === "DSH" || node.text.trim() === "DSH"));
    await sleep(700);
    report.check("新建对话框：Agent 选 DSH 后只留模型下拉", (await nodes(page)).some((node) => has(node, "模型") && node.y > 200 && node.y < 800));
    await clickText(page, "创建", (node) => node.w < 200 && node.h < 60);
    const created = await until(() => listed(), (items) => items.some((item) => !before.has(item.sessionId)), 20_000, "DSH 会话创建");
    sessionId = created.find((item) => !before.has(item.sessionId) && item.cwd !== undefined && fs.realpathSync(item.cwd) === realWs)?.sessionId ?? "";
    const view = await nodes(page);
    report.check(
      "新建后即选中该 DSH 会话：标题栏模型胶囊、输入区、底注",
      sessionId.length > 0 && view.some((node) => inTitleBar(node) && node.text === "DeepSeek-Flash") && (await dshComposer(rig).count()) === 1 && view.some((node) => has(node, `本机 · ${workspace.name}`)),
      `sessionId=${sessionId.slice(0, 16)} ${fs.existsSync("/private/tmp") ? "（/tmp 是符号链接，顺带验证路径归一）" : ""}`,
    );
    const first = sessionId.length > 0 ? await snapshot() : undefined;
    report.check("会话工作目录与机器人的真实路径一致", first !== undefined && fs.realpathSync(cwd(first)) === realWs, first === undefined ? "" : cwd(first));
  });
  if (sessionId.length === 0) return report.done(rig);

  await step(page, "发送与收尾", async () => {
    await send(rig, sessionId, INTRO);
    await waitRunning(sessionId, 500);
    const done = await waitTurnEnd(rig, sessionId, 0);
    report.check("发消息：回复落库、回合 completed", assistantText(done).length > 0 && lastTurnStatus(done) === "completed", `回复 ${String(assistantText(done).length)} 字，状态 ${String(lastTurnStatus(done))}`);
    report.check("发送后输入框清空", (await dshComposer(rig).inputValue()) === "");
    await sleep(900);
    report.check("详情面板：共 1 轮", (await nodes(page)).some((node) => node.x > 1000 && has(node, "共 1 轮")));
    await shot(page, "l3-dsh-02-first-reply");
  });

  await step(page, "工具写文件", async () => {
    const before = turnEnds(await snapshot());
    const approvalsBefore = approvals(await snapshot()).length;
    await send(rig, sessionId, WRITE_FILE);
    const done = await waitTurnEnd(rig, sessionId, before, true);
    report.check("workspace-write 下写工作区文件不弹审批、工具调用落库", toolCalls(done).includes("write") && approvals(done).length === approvalsBefore, toolCalls(done).join(","));
    report.check("文件确实写到磁盘", fs.readFileSync(path.join(DSH_WS, "dsh-out.md"), "utf8").includes("hello dsh"));
    await sleep(1200);
    await clickText(page, "改动 1", (node) => node.x > 1000 && node.h < 40);
    report.check("详情面板「改动」tab 列出 dsh-out.md", (await nodes(page)).some((node) => node.x > 1000 && node.h < 60 && has(node, "dsh-out.md")));
    await clickText(page, "文件", (node) => node.x > 1000 && node.h < 40 && node.text === "文件");
    await clickText(page, "dsh-out.md", (node) => node.x > 1000 && node.h < 40);
    report.check("点文件打开预览列", (await nodes(page)).some((node) => inTitleBar(node) && node.text === "关闭预览"));
    await shot(page, "l3-dsh-03-file");
    await clickText(page, "关闭预览", inTitleBar);
  });

  await step(page, "排队", async () => {
    const before = turnEnds(await snapshot());
    await send(rig, sessionId, ESSAY);
    await waitRunning(sessionId, 800);
    await send(rig, sessionId, QUEUED, { queued: true });
    const queuedView = await until(() => nodes(page), (list) => list.some((node) => has(node, "排队 1 条")) && list.some((node) => node.text === "撤回"), 8000, "排队 chip 出现");
    report.check("运行中再发进入宿主 inbox：输入区上方 chip「排队 1 条」+ 撤回", queuedView.some((node) => has(node, "排队 1 条") && node.y < 790));
    await shot(page, "l3-dsh-04-queued");
    await clickText(page, "撤回");
    await until(snapshot, (state) => queue(state).length === 0, 10_000, "撤回排队消息");
    // 输入框运行中的占位提示「回合运行中，发送将排队」也含「排队」二字，只认 chip 的文案
    report.check("撤回后 chip 消失", !(await nodes(page)).some((node) => has(node, "排队 1 条")));
    const done = await waitTurnEnd(rig, sessionId, before);
    report.check("被撤回的消息不会被回合消费", !userTexts(done).includes(QUEUED) && lastTurnStatus(done) === "completed");
  });

  await step(page, "停止与重试", async () => {
    const initial = await snapshot();
    const before = turnEnds(initial);
    const starts = turnStarts(initial);
    const sent = userTexts(initial).filter((text) => text === LONG_ESSAY).length;
    await send(rig, sessionId, LONG_ESSAY);
    await waitRunning(sessionId, 3000);
    await stop(rig);
    const stopped = await until(snapshot, (state) => turnEnds(state) > before, 60_000, "取消后收尾");
    report.check("停止后回合 aborted、时间线底部出现「重试」", lastTurnStatus(stopped) === "aborted" && (await nodes(page)).some((node) => node.text === "重试"), String(lastTurnStatus(stopped)));
    await shot(page, "l3-dsh-05-cancelled");
    await clickText(page, "重试");
    // 重试 = 原样重发：多出一个回合，新回合的用户消息仍是那段提示词
    await until(
      snapshot,
      (state) => turnStarts(state) > starts + 1 && userTexts(state).filter((text) => text === LONG_ESSAY).length > sent + 1,
      30_000,
      "重试重新发出",
    );
    await waitRunning(sessionId, 3000);
    await stop(rig);
    const again = await until(snapshot, (state) => turnEnds(state) > before + 1, 60_000, "再次取消后收尾");
    report.check("重试 = 原样重发本回合用户消息，且可再次停止", turnStarts(again) === starts + 2 && lastTurnStatus(again) === "aborted");
  });

  await step(page, "技能", async () => {
    const before = turnEnds(await snapshot());
    // 输入框有内容后没有 aria-label（占位提示撤掉），弹层打开时它也不在语义树里：位置和「有没有内容」都靠这些现象判断
    const empty = (): Promise<boolean> => dshComposer(rig).count().then((count) => count === 1);
    const box = (await dshComposer(rig).boundingBox()) ?? { x: 0, y: 0, width: 0, height: 0 };
    await clickText(page, "技能", (node) => node.y > 700);
    await until(() => nodes(page), (list) => list.some((node) => has(node, "/dsh-doc") && node.h < 80), 15_000, "技能菜单列出技能");
    await shot(page, "l3-dsh-06-skills");
    await clickText(page, "/dsh-doc", (node) => node.h < 80);
    const inserted = await until(empty, (isEmpty) => !isEmpty, 8000, "技能指令插入输入框").then(() => true, () => false);
    await sleep(1500);
    report.check("点选技能：指令插进输入框且不自动发送", inserted && turnEnds(await snapshot()) === before && !(await nodes(page)).some((node) => has(node, "点选后插入输入框")));
    // 顺着指令补一句话发出去：送达宿主的消息以「/dsh-doc 」开头，说明指令确实在输入框里
    await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
    await sleep(300);
    await page.keyboard.type("用一句话说说你能帮我做什么");
    await page.keyboard.press("Enter");
    const sent = await until(snapshot, (state) => userTexts(state).some((text) => text.startsWith("/dsh-doc ")), 15_000, "带技能指令的消息送达宿主");
    report.check("补一句话发送：送达的消息以「/dsh-doc 」开头", userTexts(sent).some((text) => text.startsWith("/dsh-doc ") && text.includes("用一句话说说")));
    await waitTurnEnd(rig, sessionId, before);
  });

  await step(page, "权限", async () => {
    const capsule = async (label: string): Promise<boolean> => (await nodes(page)).some((node) => node.text === label && node.y > 700);
    const pick = async (label: string): Promise<void> => {
      // 点胶囊后菜单不一定一次弹出（焦点还停在输入框时首下点击偶尔被吞），没开就再点
      for (let attempt = 0; ; attempt++) {
        await clickText(page, permission(await snapshot()), (node) => node.y > 700);
        const opened = await until(() => nodes(page), (list) => list.some((node) => node.role === "button" && node.text === label), 3000, "权限菜单弹出").then(
          () => true,
          () => false,
        );
        if (opened) break;
        if (attempt >= 2) throw new Error("权限菜单没有弹出");
      }
      await clickText(page, label, (node) => node.role === "button" && node.text === label);
    };
    await pick("read-only");
    await until(snapshot, (state) => permission(state) === "read-only", 10_000, "权限切到 read-only");
    report.check("权限胶囊切到 read-only：胶囊与宿主一致", await capsule("read-only"));
    await clickText(page, "read-only", (node) => node.y > 700);
    await clickText(page, "danger-full-access", (node) => node.role === "button" && node.text === "danger-full-access");
    await until(() => nodes(page), (list) => list.some((node) => has(node, "启用高风险模式")), 8000, "高风险二次确认");
    report.check("高危预设选择前二次确认", true);
    await clickText(page, "取消", (node) => node.y < 700 && node.role === "button");
    // 取消二次确认后回到权限菜单（可以换一项），按 Esc 收掉再看胶囊
    await until(() => nodes(page), (list) => !list.some((node) => has(node, "启用高风险模式")), 8000, "二次确认关闭");
    report.check("二次确认里取消：权限不变", permission(await snapshot()) === "read-only" && (await nodes(page)).some((node) => node.role === "button" && node.text === "read-only"));
    await page.keyboard.press("Escape");
    await until(() => nodes(page), (list) => !list.some((node) => node.role === "button" && node.text === "danger-full-access"), 8000, "权限菜单收起");
    report.check("收起菜单后胶囊仍是 read-only", await capsule("read-only"));
    await pick("workspace-write");
    await until(snapshot, (state) => permission(state) === "workspace-write", 10_000, "权限切回 workspace-write");
    report.check("权限胶囊切回 workspace-write", await capsule("workspace-write"));
  });

  await step(page, "模型", async () => {
    await clickText(page, "DeepSeek-Flash", inTitleBar);
    await until(() => nodes(page), (list) => list.some((node) => has(node, "引擎默认（")), 10_000, "模型菜单");
    report.check("标题栏模型胶囊：菜单列出引擎默认路由", true);
    await page.keyboard.press("Escape");
    await sleep(600);
    report.check("Esc 关闭模型菜单", !(await nodes(page)).some((node) => has(node, "引擎默认（")));
  });

  await step(page, "重命名 / 置顶 / 归档撤销", async () => {
    const title = `L3 DSH ${Date.now().toString(36)}`;
    if (!(await nodes(page)).some((node) => node.text === "收起会话列表")) await clickText(page, "展开会话列表");
    await clickText(page, "对话操作", inTitleBar);
    await sleep(600);
    await clickText(page, "重命名", (node) => node.role === "menuitem");
    await page.locator('input[aria-label="标题"]').fill(title);
    await clickText(page, "保存", (node) => node.w < 120 && node.h < 60);
    await until(listed, (items) => items.some((item) => item.sessionId === sessionId && item.title === title), 10_000, "重命名落库");
    report.check("标题栏菜单重命名：落库且标题栏更新", (await nodes(page)).some((node) => inTitleBar(node) && has(node, title)));

    await openRowMenu(rig);
    await clickText(page, "置顶", (node) => node.role === "menuitem");
    await until(listed, (items) => items.some((item) => item.sessionId === sessionId && item.pinned === true), 10_000, "置顶落库");
    // 界面上的列表要等重拉后才反映置顶：菜单里出现「取消置顶」才算
    const menuShowsUnpin = async (): Promise<boolean> => {
      await openRowMenu(rig);
      const shown = (await nodes(page)).some((node) => node.role === "menuitem" && has(node, "取消置顶"));
      if (shown) return true;
      await page.keyboard.press("Escape");
      await until(() => nodes(page), (list) => !list.some((node) => node.role === "menuitem"), 5000, "菜单收起");
      return false;
    };
    await until(menuShowsUnpin, Boolean, 10000, "会话行菜单变成「取消置顶」").catch((error: unknown) => report.check("会话行菜单置顶：菜单变「取消置顶」", false, error instanceof Error ? error.message : String(error)));
    report.check("会话行菜单置顶：落库且菜单变「取消置顶」", (await nodes(page)).some((node) => node.role === "menuitem" && has(node, "取消置顶")));
    await clickText(page, "取消置顶", (node) => node.role === "menuitem");
    await until(listed, (items) => items.some((item) => item.sessionId === sessionId && item.pinned !== true), 10_000, "取消置顶落库");

    await openRowMenu(rig);
    await clickText(page, "归档会话", (node) => node.role === "menuitem");
    await sleep(600);
    await clickText(page, "归档", (node) => node.w < 140 && node.h < 60);
    await until(listed, (items) => !items.some((item) => item.sessionId === sessionId), 10_000, "归档落库");
    report.check("归档：会话从列表消失、提示条带「撤销」", !(await nodes(page)).some((node) => inSessionColumn(node) && has(node, title)) && (await nodes(page)).some((node) => node.text === "撤销"));
    await clickText(page, "撤销");
    await until(listed, (items) => items.some((item) => item.sessionId === sessionId), 10_000, "撤销归档");
    report.check("撤销归档：会话行回来", (await nodes(page)).some((node) => inSessionColumn(node) && has(node, title)));
    await clickText(page, title, inSessionColumn);
    await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && has(node, title)), 10_000, "重新选中");
  });

  await step(page, "刷新", async () => {
    await load(page);
    await clickText(page, workspace.name, (node) => node.x < 245 && node.y > 60 && node.h < 90);
    const view = await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && node.text === "DeepSeek-Flash"), 15_000, "刷新后回到该机器人的 DSH 会话");
    report.check("刷新后回到该机器人的 DSH 会话：历史在、输入区就绪", view.some((node) => node.text === "改动 1") && (await dshComposer(rig).count()) === 1);
    await shot(page, "l3-dsh-07-reloaded");
  });

  return report.done(rig);
}

async function main(): Promise<number> {
  const workspace = await prepareWorkspace();
  const realWs = fs.realpathSync(DSH_WS);
  for (const item of await listed()) {
    if (item.cwd !== undefined && fs.realpathSync(item.cwd) === realWs) await api.post("/api/dsh/session/archive", { sessionId: item.sessionId });
  }
  const rig = await open();
  try {
    return await run(rig, workspace);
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
