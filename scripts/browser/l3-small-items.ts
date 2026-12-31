import fs from "node:fs";
import path from "node:path";
import type { WorkspaceRecord } from "../../server/src/agents/types.js";
import { Api, clickText, has, inTitleBar, load, nodes, open, reporter, shot, sleep, textareaValues, typeIntoField, until, words, type Rig, type SemNode } from "./lib.js";
import { DEMO_WS, ensureWorkspace, finishTurn, items, send } from "./flows.js";

// M4 收官精选小项的浏览器 L3（手动跑，永不进 CI）：秘钥打码 + 剥 ANSI、记住选中、草稿、粘贴附件、文件树过滤、应用版本
// 前置同 l3-claude：隔离实例已起、本机 claude CLI 可用且有凭据。会真的调用模型（两回合）
const SECOND_WS = "/tmp/fleet-l3/demo-ws-2";
const INTRO = "用一句话介绍你自己。";
const SECRET = "abc12345xyz";
const COLORED = "运行 shell 命令，必须原样执行这条命令：`printf '\\033[31mAPI_KEY=" + SECRET + "\\033[0m\\n'`。然后用一句话说完成了。";
const DRAFT = "草稿：还没发出去的一句话";
const PASTE_ASK = "我粘贴了一张图片，用一句话描述它。";
const PNG_1X1 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";

const report = reporter("l3-small-items");
const api = new Api();

// 步骤失败不中断后续步骤；留一张现场截图便于事后定位
let failed = 0;
async function step(page: Rig["page"], name: string, run: () => Promise<void>): Promise<void> {
  try {
    await run();
  } catch (error) {
    await shot(page, `l3-small-items-fail-${String(++failed)}`);
    report.check(`${name}：流程中断`, false, error instanceof Error ? error.message : String(error));
  }
}

const pref = (rig: Rig, key: string): Promise<string | null> => rig.page.evaluate((name: string) => localStorage.getItem(name), key);
// 机器人行按几何找（与 l3-workbench 同）：选中或悬停时行尾的菜单钮进了语义树，行本身变成 group
const botRows = (list: SemNode[]): SemNode[] =>
  list.filter((node) => node.x >= 41 && node.x < 60 && node.w >= 180 && node.w <= 200 && node.h >= 50 && node.h <= 66 && node.y > 130);
const firstLine = (node: SemNode): string => (node.label || node.text).split("\n")[0]?.trim() ?? "";

// 输入框里的草稿在语义树里看不到（TextField 的文本只存在于 DOM 编辑元素）：先点一下让它聚焦，再从 DOM 读值
async function composerValue(page: Rig["page"]): Promise<string> {
  const point = await page.evaluate(() => {
    for (const element of Array.from(document.querySelectorAll("textarea"))) {
      const rect = element.getBoundingClientRect();
      if (rect.width > 300 && rect.height > 0 && rect.y > 600) return { x: rect.x + 12, y: rect.y + rect.height / 2 };
    }
    return null;
  });
  if (point === null) return "";
  await page.mouse.click(point.x, point.y);
  await sleep(400);
  return (await textareaValues(page)).find((value) => value.length > 0) ?? "";
}

async function selectBot(page: Rig["page"], name: string): Promise<void> {
  const row = botRows(await nodes(page)).find((node) => firstLine(node) === name);
  if (row === undefined) throw new Error(`找不到机器人行 ${name}`);
  await page.mouse.click(row.x + 60, row.y + row.h / 2);
  await sleep(800);
}

function prepare(): void {
  fs.mkdirSync(path.join(DEMO_WS, "node_modules", "pkg"), { recursive: true });
  fs.writeFileSync(path.join(DEMO_WS, "node_modules", "pkg", "README.md"), "# dep\n");
  fs.mkdirSync(path.join(DEMO_WS, "docs"), { recursive: true });
  fs.writeFileSync(path.join(DEMO_WS, "docs", "guide.md"), "# 指南\n");
  fs.mkdirSync(SECOND_WS, { recursive: true });
  fs.writeFileSync(path.join(SECOND_WS, "README.md"), "# demo-ws-2\n");
}

async function run(rig: Rig, workspace: WorkspaceRecord, second: WorkspaceRecord): Promise<number> {
  const { page } = rig;
  let conversationId = "";

  await step(page, "新建对话", async () => {
    await clickText(page, "新建对话", inTitleBar);
    // 标题栏 [+] 现在打开全页新建对话（M5）：确认机器人胶囊已落目标机器人，不是就手动选
    await until(() => nodes(page), (list) => list.some((node) => has(node, "今天要做什么")), 10_000, "新建对话页");
    if (!(await nodes(page)).some((node) => has(node, workspace.name) && node.y > 300)) {
      await clickText(page, "机器人 / 工作目录");
      await clickText(page, workspace.name, (node) => node.h < 40);
    }
    await clickText(page, "创建对话");
    const created = await until(
      () => api.state(),
      (state) => state.conversations.some((record) => record.workspaceId === workspace.id && record.title === ""),
      10_000,
      "对话创建落库",
    );
    conversationId =
      created.conversations
        .filter((record) => record.workspaceId === workspace.id && record.title === "")
        .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))[0]?.id ?? "";
    if (conversationId.length === 0) throw new Error("没找到新建的对话");
  });

  await step(page, "秘钥打码与剥 ANSI", async () => {
    await send(rig, api, conversationId, INTRO);
    await finishTurn(rig, api, conversationId, 0, false);
    await send(rig, api, conversationId, COLORED);
    const snapshot = await finishTurn(rig, api, conversationId, 1, true);
    const output = items(snapshot, "tool")
      .map((item) => item.output)
      .find((value) => typeof value === "string" && value.includes(SECRET)) as string | undefined;
    report.check(
      "服务端落库的工具输出已剥掉 ANSI 转义",
      output !== undefined && !output.includes("\u001B") && !output.includes("[31m"),
      `output=${JSON.stringify(output)}`,
    );
    await until(() => nodes(page), (list) => list.some((node) => /已完成 · [1-9]\d* 次工具调用/.test(words(node))), 8000, "回合摘要出现").catch(() => undefined);
    await clickText(page, "次工具调用");
    const cards = (await nodes(page)).filter((node) => has(node, "Bash："));
    report.check(
      "工具卡标题里的凭据已打码（API_KEY=****），原文不再出现",
      cards.some((node) => has(node, "API_KEY=****")) && !cards.some((node) => has(node, SECRET)),
      cards.map(words).join(" | ").slice(0, 200),
    );
    await shot(page, "l3-small-items-01-redacted");
  });

  await step(page, "记住上次选中", async () => {
    const stored = await pref(rig, "fleet.selection");
    report.check("选中项写入 localStorage", stored === JSON.stringify(["conversation", workspace.id, conversationId]), stored ?? "null");
    await load(page);
    const title = (await api.snapshot(conversationId)).conversation.title;
    report.check("刷新后回到同一个会话", (await nodes(page)).some((node) => inTitleBar(node) && has(node, title)), title);
    await page.evaluate((value: string) => localStorage.setItem("fleet.selection", value), JSON.stringify(["conversation", "nope", "nope"]));
    await load(page);
    const fallback = await nodes(page);
    report.check(
      "选中项失效时回落，不空白",
      fallback.some((node) => inTitleBar(node) && (has(node, workspace.name) || has(node, "新对话") || has(node, title))),
      fallback.filter(inTitleBar).map(words).join(" | ").slice(0, 160),
    );
  });

  await step(page, "草稿与粘贴附件", async () => {
    const box = rig.page.locator('textarea[aria-label^="给 "]');
    await until(() => box.count(), (count) => count === 1, 10_000, "输入区就绪");
    await typeIntoField(page, box, DRAFT);
    // 合成一次带 1×1 PNG 的 paste 事件派发到当前焦点（page.evaluate 回调里不能定义内部函数，逐字节解码用循环）
    await page.evaluate((b64: string) => {
      const binary = atob(b64);
      const bytes = new Uint8Array(binary.length);
      for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
      const transfer = new DataTransfer();
      transfer.items.add(new File([bytes], "pasted.png", { type: "image/png" }));
      (document.activeElement ?? document.body).dispatchEvent(new ClipboardEvent("paste", { clipboardData: transfer, bubbles: true, cancelable: true }));
    }, PNG_1X1);
    await until(() => nodes(page), (list) => list.some((node) => has(node, "移除附件") || has(node, "pasted.png")), 15_000, "粘贴的附件出现在待发区");
    report.check("粘贴剪贴板图片：进入待发附件", true);

    await selectBot(page, second.name);
    report.check("切到别的机器人：不带上一个会话的草稿与附件", !(await textareaValues(page)).some((value) => value.includes(DRAFT)) && !(await nodes(page)).some((node) => has(node, "移除附件")));
    await selectBot(page, workspace.name);
    const draft = await until(
      () => composerValue(page),
      (value) => value.includes(DRAFT),
      10_000,
      "切回后草稿文字回来",
    );
    report.check("切回：未发送的文字还在", draft === DRAFT, draft.slice(0, 60));
    report.check("切回：待发附件还在（缩略图 + 移除钮）", (await nodes(page)).some((node) => has(node, "移除附件")));
    await shot(page, "l3-small-items-02-draft");

    // 草稿文字换成正式消息，带着粘贴的附件发出去
    await composerValue(page);
    await page.keyboard.press("ControlOrMeta+a");
    await page.keyboard.type(PASTE_ASK, { delay: 5 });
    await page.keyboard.press("Enter");
    const sent = await until(
      () => api.snapshot(conversationId),
      (state) => state.events.some((record) => record.event.type === "user-message" && record.event.text === PASTE_ASK),
      15_000,
      "消息落库",
    );
    const user = sent.events.flatMap((record) => (record.event.type === "user-message" ? [record.event] : [])).at(-1);
    report.check(
      "带着粘贴的附件发出：user-message 带 1 个附件 pasted.png",
      user?.attachments?.length === 1 && user.attachments[0]?.name === "pasted.png",
      JSON.stringify(user?.attachments),
    );
    const after = await finishTurn(rig, api, conversationId, 2, true);
    report.check("带附件的回合正常收尾", after.conversation.status !== "running", String(after.conversation.status));
  });

  await step(page, "文件树过滤", async () => {
    await clickText(page, "文件", (node) => node.x > 1000 && node.h < 40 && node.text === "文件");
    const filter = page.locator('input[aria-label="过滤文件名"]');
    await until(() => filter.count(), (count) => count === 1, 10_000, "过滤框出现");
    const filterHandle = await filter.elementHandle();
    await typeIntoField(page, filter, "README");
    // 未过滤的树本身就有 README.md：必须等 node_modules 也消失，才是命中列表真的换上了
    await until(() => nodes(page), (list) => list.some((node) => has(node, "README.md")) && !list.some((node) => has(node, "node_modules")), 10_000, "过滤结果出现");
    const matched = await nodes(page);
    report.check("过滤 README：列出根目录的 README.md，跳过 node_modules", matched.some((node) => has(node, "README.md")) && !matched.some((node) => has(node, "node_modules")), matched.filter((node) => node.x > 1000 && node.y > 100).map(words).join(" | ").slice(0, 160));

    if (filterHandle === null) throw new Error("没有过滤框句柄");
    await filterHandle.click();
    await sleep(300);
    await filterHandle.fill("guide");
    await until(() => nodes(page), (list) => list.some((node) => has(node, "docs/guide.md")), 10_000, "过滤出 docs/guide.md");
    await clickText(page, "docs/guide.md");
    await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && node.text === "关闭预览"), 10_000, "预览打开");
    report.check("过滤 docs/guide.md：点按在预览列打开", (await nodes(page)).some((node) => inTitleBar(node) && has(node, "guide.md")));
    await until(() => nodes(page), (list) => list.some((node) => has(node, "清除过滤")), 8000, "清除过滤钮出现");
    await clickText(page, "清除过滤");
    await until(() => filter.count(), (count) => count === 1, 5000, "过滤框清空");
    await until(() => nodes(page), (list) => list.some((node) => node.x > 1000 && node.y > 40 && has(node, "guide.md")), 5000, "树里出现 guide.md");
    report.check("清除过滤：树回来，命中所在的 docs 已展开", true);
    await shot(page, "l3-small-items-03-filter");
  });

  await step(page, "关于页应用版本", async () => {
    const health = await api.get<{ version: string; commit?: string }>("/api/healthz");
    const label = [health.version, health.commit].filter(Boolean).join(" · ");
    await clickText(page, "设置", (node) => node.x < 40 && node.y > 800);
    await clickText(page, "关于", (node) => node.x >= 40 && node.x < 310 && node.h < 60);
    await until(() => nodes(page), (list) => list.some((node) => has(node, label)), 10_000, "应用版本显示");
    report.check("关于页显示应用版本与提交号", (await nodes(page)).some((node) => has(node, label)), label);
    await clickText(page, "工作台", (node) => node.x < 40 && node.y < 80);
  });

  return report.done(rig);
}

async function main(): Promise<number> {
  prepare();
  const workspace = await ensureWorkspace(api);
  const second = await ensureWorkspace(api, SECOND_WS);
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
