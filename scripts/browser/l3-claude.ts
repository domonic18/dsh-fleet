import fs from "node:fs";
import { execFileSync } from "node:child_process";
import path from "node:path";
import type { ConversationSnapshot } from "../../server/src/agents/timeline.js";
import type { WorkspaceRecord } from "../../server/src/agents/types.js";
import { Api, OUT, clickText, has, inTitleBar, load, nodes, open, reporter, shot, sleep, smallest, until, words, type Rig, type SemNode } from "./lib.js";
import { DEMO_WS, approvalChoice, composer, diffOf, ensureWorkspace, finishTurn, itemText, items, lastTurnEnd, send, stop, turnEnds, userMessages, waitRunning } from "./flows.js";

// 真实 Claude Code 的浏览器 L3（手动跑，永不进 CI）：新建 → 发消息 → 审批 → 改文件 → 排队 → 取消重试 → 刷新 → 附件
// 前置：隔离实例已起（见 lib.ts 顶注），本机 claude CLI 可用且有凭据。会真的调用模型、真的改 DEMO_WS 里的文件
const INTRO = "用一句话介绍你自己。";
const APPROVAL = "运行 shell 命令 `echo hello > l3-out.txt`，然后告诉我完成了。";
const EDIT_FILES = "新建文件 hello.md，内容为一行「# 你好」；再编辑 README.md，在末尾追加一行指向 hello.md 的链接。只做这两件事，不要运行命令。";
const ESSAY = "写一篇约 400 字的短文，介绍 Unix shell 的历史，直接输出正文，不要向我提问。";
const ESSAY_TAIL = "再用一句话总结上文。";
const LONG_ESSAY = "写一篇 2000 字的长文，介绍操作系统内核的发展史，直接输出正文，不要向我提问。";
const AGAIN = "运行 shell 命令 `echo again >> l3-out.txt`，然后告诉我完成了。";
const ATTACH_ASK = "我附了两个文件，各用一句话说明它们的内容。";

interface GitStatusBody {
  status: { kind: string; entries: { path: string; code: string }[] };
}

const report = reporter("l3-claude");
const api = new Api();

// 步骤失败不中断后续步骤；留一张现场截图便于事后定位
let failed = 0;
async function step(page: Rig["page"], name: string, run: () => Promise<void>): Promise<void> {
  try {
    await run();
  } catch (error) {
    await shot(page, `l3-claude-fail-${String(++failed)}`);
    report.check(`${name}：流程中断`, false, error instanceof Error ? error.message : String(error));
  }
}

async function run(rig: Rig, workspace: WorkspaceRecord): Promise<number> {
  const { page } = rig;
  let conversationId = "";
  let snapshot: ConversationSnapshot | undefined;
  let before = 0;
  const current = (): ConversationSnapshot => {
    if (snapshot === undefined) throw new Error("前序步骤失败，没有可用的对话快照");
    return snapshot;
  };

  await step(page, "新建对话", async () => {
    const first = await nodes(page);
    report.check(
      "首屏：侧栏列出机器人、会话列默认收起、状态栏在",
      first.some((node) => node.x < 245 && has(node, workspace.name)) && first.some((node) => node.text === "展开会话列表") && first.some((node) => node.y > 860 && has(node, "本机工作台")),
    );
    await clickText(page, "新建对话", inTitleBar);
    await sleep(700);
    const dialog = await nodes(page);
    report.check("新建对话框：机器人与 Claude Code 已预选", dialog.some((node) => has(node, workspace.name) && has(node, "机器人")) && dialog.some((node) => has(node, "Claude Code")));
    await clickText(page, "创建", (node) => node.w < 200 && node.h < 60);
    const created = await until(() => api.state(), (state) => state.conversations.some((record) => record.title === ""), 10_000, "对话创建落库");
    conversationId = created.conversations.find((record) => record.title === "")?.id ?? "";
    const shown = await nodes(page);
    report.check(
      "新建后：标题栏「新对话」、输入区就绪、详情面板默认展开",
      conversationId.length > 0 && shown.some((node) => inTitleBar(node) && has(node, "新对话")) && shown.some((node) => inTitleBar(node) && node.text === "对话详情") && (await composer(rig).count()) === 1,
    );
  });

  await step(page, "首条消息", async () => {
    await send(rig, api, conversationId, INTRO);
    snapshot = await finishTurn(rig, api, conversationId, 0, false);
    const reply = items(snapshot, "assistant").map(itemText).join("");
    const end = lastTurnEnd(snapshot);
    report.check("发消息：回复落库、turn-end ok 且带用量", reply.length > 0 && end?.status === "ok" && end.usage !== undefined, `回复 ${String(reply.length)} 字`);
    // 回合收尾到操作行上屏隔着 SSE 渲染与语义树刷新，轮询等它出现（固定 sleep 在冷启动首回合会取早）
    // 脚注与复制钮在语义树里有时是独立文本节点、有时并进所在行的 aria-label，两处都认
    const actionRow = (list: SemNode[]): boolean =>
      list.some((node) => has(node, "复制回复")) && list.some((node) => node.h <= 120 && /\d+ 秒 · \d+ 步 · [\d.k]+ tokens/.test(words(node)));
    await until(() => nodes(page), actionRow, 8000, "回复操作行出现").catch(() => undefined);
    const shown = await nodes(page);
    const resolved = current().conversation.resolvedModel ?? "";
    const header = (list: SemNode[]): boolean =>
      list.some((node) => inTitleBar(node) && has(node, INTRO)) && (resolved.length === 0 || list.some((node) => inTitleBar(node) && has(node, resolved)));
    await until(() => nodes(page), header, 8000, "标题栏标题与模型胶囊更新").catch(() => undefined);
    report.check(
      "标题栏标题取首条消息、模型胶囊显示 CLI 实际上报的模型",
      header(await nodes(page)),
      `resolvedModel=${resolved}`,
    );
    report.check("回复操作行「复制回复」与统计脚注出现", actionRow(shown));
    report.check("详情面板：共 1 轮、用量合计", shown.some((node) => has(node, "共 1 轮") && has(node, "已用")));
    // 信息卡次要区域的文本挂在可选中文本域的 aria-label 上，不在 flt-semantics 节点里
    const labels = await page.evaluate(() => Array.from(document.querySelectorAll("textarea")).map((element) => element.getAttribute("aria-label") ?? ""));
    report.check(
      "详情面板信息卡的创建 / 更新时间是人读的本地时间",
      labels.some((label) => /创建时间\n\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}/.test(label)) && labels.some((label) => /更新时间\n\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}/.test(label)),
      labels.find((label) => label.includes("创建时间"))?.slice(0, 80),
    );
    await shot(page, "l3-claude-02-first-reply");
  });

  await step(page, "工具调用与审批", async () => {
    before = turnEnds(current());
    await send(rig, api, conversationId, APPROVAL);
    await until(() => nodes(page), (list) => list.some((node) => node.text === "允许"), 150_000, "审批卡出现");
    // 状态栏计数来自 3s 轮询的目录快照，审批卡（SSE 即时）出现后最多滞后一轮
    const waiting = await until(
      () => nodes(page),
      (list) => list.some((node) => node.text === "拒绝") && list.some((node) => node.y > 860 && node.text === "运行中 1") && list.some((node) => node.y > 860 && node.text === "待确认 1"),
      8000,
      "审批卡与状态栏计数",
    );
    report.check("审批卡：允许 / 拒绝按钮、状态栏运行中与待确认", waiting.some((node) => node.text === "拒绝") && waiting.some((node) => node.y > 860 && node.text === "待确认 1"));
    report.check("state.pendingRequests 计到这次审批", ((await api.state()).pendingRequests[conversationId] ?? 0) === 1);
    await shot(page, "l3-claude-03-approval");
    await clickText(page, "允许", (node) => node.text === "允许" || node.label === "允许");
    snapshot = await finishTurn(rig, api, conversationId, before, true);
    const tool = items(snapshot, "tool").at(-1);
    const approval = items(snapshot, "approval").at(-1);
    report.check("批准后命令执行完成、审批条目 resolved(allow)", tool?.toolName === "Bash" && tool.status === "done" && approvalChoice(approval) === "allow");
    report.check("命令确实在磁盘上执行", fs.readFileSync(path.join(DEMO_WS, "l3-out.txt"), "utf8").trim() === "hello");
    // 工具调用次数随模型行为变（可能多跑一条验证命令），只断言「有工具调用、有一次审批」
    await until(() => nodes(page), (list) => list.some((node) => /已完成 · [1-9]\d* 次工具调用 · \d+ 条消息 · 1 次审批/.test(words(node))), 8000, "回合摘要出现").catch(() => undefined);
    const summary = (await nodes(page)).filter((node) => node.h <= 120 && /已完成 · /.test(words(node))).map(words).join(" | ");
    report.check("回合摘要「已完成 · N 次工具调用 · 1 条消息 · 1 次审批」", /已完成 · [1-9]\d* 次工具调用 · \d+ 条消息 · 1 次审批/.test(summary), summary.slice(0, 120));
    await clickText(page, "次工具调用");
    const expanded = await nodes(page);
    // 命令怎么写由模型定（可能先 ls 再写、用绝对路径），只断言卡片标题取自实际命令而不是工具名
    const titleHead = typeof tool?.title === "string" ? tool.title.slice(0, 10) : "";
    report.check(
      "展开摘要有 Bash 工具卡，标题是命令本身而不是「Bash：Bash」",
      titleHead.length > 0 && expanded.some((node) => node.role === "button" && has(node, `Bash：${titleHead}`)) && !expanded.some((node) => has(node, "Bash：Bash")),
      `title=${String(tool?.title)}`,
    );
  });

  await step(page, "改文件", async () => {
    before = turnEnds(current());
    await send(rig, api, conversationId, EDIT_FILES);
    snapshot = await finishTurn(rig, api, conversationId, before, true);
    const diffs = current().timeline.entries.flatMap((entry) => (entry.type === "item" ? [diffOf(entry.item)] : []));
    const git = await api.post<GitStatusBody>("/api/agents/git/status", { path: DEMO_WS });
    const codes = new Map((git.status.entries ?? []).map((entry) => [entry.path, entry.code]));
    report.check("Write / Edit 各带一个 diff 条目", diffs.filter((diff) => diff !== undefined).length === 2 && diffs.some((diff) => diff?.path.endsWith("hello.md")), diffs.map((diff) => diff?.path).join(", "));
    report.check(
      "磁盘与 git：hello.md 新增、README.md 已修改",
      fs.readFileSync(path.join(DEMO_WS, "hello.md"), "utf8").includes("# 你好") && codes.get("hello.md") === "?" && codes.get("README.md") === "M",
      JSON.stringify(Array.from(codes)),
    );
    await sleep(1200);
    await clickText(page, "改动 2", (node) => node.x > 1000 && node.h < 40);
    const changes = await nodes(page);
    report.check(
      "详情面板「改动」tab 列出两个文件",
      changes.some((node) => node.x > 1000 && node.h < 60 && has(node, "hello.md")) && changes.some((node) => node.x > 1000 && node.h < 60 && has(node, "README.md")),
    );
    await shot(page, "l3-claude-04-changes");
    await clickText(page, "文件", (node) => node.x > 1000 && node.h < 40 && node.text === "文件");
    await until(() => nodes(page), (list) => list.some((node) => node.x > 1000 && node.h < 40 && has(node, "hello.md")), 15_000, "文件树出现新文件");
    await clickText(page, "hello.md", (node) => node.x > 1000 && node.h < 40);
    const preview = await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && node.text === "关闭预览"), 15_000, "预览列打开");
    report.check("点文件打开预览列：标题栏文件段 + 关闭预览 + 复制全文", preview.some((node) => inTitleBar(node) && has(node, "hello.md")) && preview.some((node) => node.text === "复制全文"));
    await shot(page, "l3-claude-05-preview");
    await clickText(page, "关闭预览", inTitleBar);
    report.check("关闭预览后文件段消失", !(await nodes(page)).some((node) => node.text === "关闭预览"));
  });

  await step(page, "排队", async () => {
    before = turnEnds(current());
    await send(rig, api, conversationId, ESSAY);
    await waitRunning(api, conversationId, 1500);
    await send(rig, api, conversationId, ESSAY_TAIL, { queued: true });
    const queued = await until(() => nodes(page), (list) => list.some((node) => has(node, "排队 1 条")) && list.some((node) => node.text === "撤回"), 8000, "排队 chip 出现");
    report.check("运行中再发进入排队：输入区上方 chip「排队 1 条」+ 撤回", queued.some((node) => has(node, "排队 1 条") && node.y < 790) && queued.some((node) => node.text === "撤回"));
    await shot(page, "l3-claude-06-queued");
    await finishTurn(rig, api, conversationId, before, false);
    snapshot = await until(() => api.snapshot(conversationId), (state) => turnEnds(state) >= before + 2 && state.conversation.status === "idle", 180_000, "排队消息续跑完成");
    report.check(
      "排队消息在首回合收尾后自动续跑、队列清空",
      userMessages(current()).some((message) => message.text === ESSAY_TAIL) && (current().conversation.queued ?? []).length === 0 && lastTurnEnd(current())?.status === "ok",
    );
  });

  await step(page, "取消与重试", async () => {
    before = turnEnds(current());
    await send(rig, api, conversationId, LONG_ESSAY);
    await waitRunning(api, conversationId, 4000);
    await stop(rig);
    snapshot = await until(() => api.snapshot(conversationId), (state) => state.conversation.status !== "running", 60_000, "取消后收尾");
    report.check("停止后回合 cancelled、时间线底部出现「重试」", lastTurnEnd(current())?.status === "cancelled" && (await nodes(page)).some((node) => node.text === "重试"));
    await shot(page, "l3-claude-07-cancelled");
    await clickText(page, "重试");
    await until(
      () => api.snapshot(conversationId),
      (state) => state.conversation.status === "running" && userMessages(state).filter((message) => message.text === LONG_ESSAY).length === 2,
      60_000,
      "重试重新发出",
    );
    await stop(rig);
    snapshot = await until(() => api.snapshot(conversationId), (state) => state.conversation.status !== "running", 60_000, "再次取消后收尾");
    report.check("重试 = 原样重发本回合用户消息，且可再次停止", userMessages(current()).filter((message) => message.text === LONG_ESSAY).length === 2 && lastTurnEnd(current())?.status === "cancelled");
  });

  await step(page, "刷新时审批卡保持可应答", async () => {
    before = turnEnds(current());
    await send(rig, api, conversationId, AGAIN);
    await until(() => nodes(page), (list) => list.some((node) => node.text === "允许"), 150_000, "审批卡出现");
    const composerTop = (await composer(rig).boundingBox())?.y ?? 790;
    const inTimeline = (node: { text: string; label: string; y: number; h: number }): boolean => node.y > 40 && node.y + node.h < composerTop;
    await load(page);
    const reloaded = await until(
      () => nodes(page),
      (list) => list.some((node) => node.text === "允许" && inTimeline(node)),
      30_000,
      "刷新后审批卡仍在且在视口内",
    );
    report.check(
      "运行中刷新：回到同一会话，审批卡仍是 pending 可应答、且就在视口里（长对话滚到底）",
      (await api.snapshot(conversationId)).conversation.status === "running",
    );
    const live = await api.snapshot(conversationId);
    const runningTool = live.timeline.entries.flatMap((entry) => (entry.type === "item" ? [entry.item] : [])).find((item) => item.kind === "tool" && !item.finished);
    report.check(
      "运行中刷新：等审批的工具条目保持「运行中」，不被快照回放标成中断",
      runningTool?.status === "running" && reloaded.some((node) => node.text === "运行中" && inTimeline(node)) && !reloaded.some((node) => node.text === "中断" && inTimeline(node)),
      `工具条目状态 ${String(runningTool?.status)}`,
    );
    await shot(page, "l3-claude-08-reloaded-approval");
    await clickText(page, "允许", (node) => node.text === "允许" || node.label === "允许");
    snapshot = await finishTurn(rig, api, conversationId, before, true);
    report.check("刷新后应答仍能完成回合", lastTurnEnd(current())?.status === "ok");
  });

  await step(page, "切换模型", async () => {
    // 胶囊平时显示 CLI 实际上报的模型；换模型后旧上报不再可信，应立即显示新选的模型
    const pill = async (): Promise<string> => smallest(await nodes(page), (node) => inTitleBar(node) && node.role === "button" && node.x > 900 && node.x < 1145)?.text ?? "";
    const before = await pill();
    await api.post("/api/agents/conversation/configure", { conversationId, model: "sonnet" });
    const switched = await api.snapshot(conversationId);
    await load(page);
    await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && node.text === "sonnet"), 15_000, "胶囊显示新模型");
    report.check("切换模型后：resolvedModel 清除、头部胶囊显示新模型", switched.conversation.resolvedModel === undefined && (await pill()) === "sonnet", `切换前 ${before}`);
    await api.post("/api/agents/conversation/configure", { conversationId, model: "" });
    await load(page);
    const restored = await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && node.text === "默认模型"), 15_000, "胶囊回落默认");
    report.check("恢复默认模型后：胶囊显示「默认模型」", restored.some((node) => inTitleBar(node) && node.text === "默认模型"));
  });

  await step(page, "附件", async () => {
    before = turnEnds(current());
    const note = path.join(OUT, "l3-note.txt");
    const image = path.join(OUT, "l3-dot.png");
    fs.writeFileSync(note, "L3 附件：这是一段说明文字，共一行。\n");
    fs.writeFileSync(image, Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==", "base64"));
    const [chooser] = await Promise.all([page.waitForEvent("filechooser"), clickText(page, "添加附件", (node) => node.y > 700)]);
    await chooser.setFiles([note, image]);
    await until(() => nodes(page), (list) => list.some((node) => has(node, "l3-note.txt") && node.y < 790), 20_000, "待发区出现附件 chip");
    await shot(page, "l3-claude-08-attachments");
    await send(rig, api, conversationId, ATTACH_ASK);
    snapshot = await finishTurn(rig, api, conversationId, before, true);
    report.check("文件选择器上传两个附件并随消息发送", (userMessages(current()).at(-1)?.attachments?.length ?? 0) === 2 && lastTurnEnd(current())?.status === "ok");
    // 文本附件是路径引用，CLI 要自己读暂存目录（工作区外）里的文件：默认权限下 Read 不该为此弹审批
    //（模型自己另起 Bash 探查仍会弹审批，那是默认权限的正常行为，不算这一项）
    const turnStart = current().events.findLastIndex((record) => record.event.type === "user-message");
    const approvals = current().events
      .slice(turnStart)
      .flatMap((record) => (record.event.type === "item-start" && record.event.kind === "approval" ? [record.event.title ?? "?"] : []));
    report.check("读文本附件不弹审批", !approvals.includes("Read"), approvals.join(",") || "本回合无审批");
  });

  return report.done(rig);
}

async function main(): Promise<number> {
  const workspace = await ensureWorkspace(api);
  for (const record of (await api.state()).conversations) {
    await api.post("/api/agents/conversation/delete", { conversationId: record.id });
  }
  for (const name of ["l3-out.txt", "hello.md"]) {
    fs.rmSync(path.join(DEMO_WS, name), { force: true });
  }
  execFileSync("git", ["-C", DEMO_WS, "checkout", "--", "README.md"]);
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
