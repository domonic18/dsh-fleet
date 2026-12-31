import { execFileSync } from "node:child_process";
import fs from "node:fs";
import { homedir } from "node:os";
import path from "node:path";
import type { ConversationRecord, WorkspaceRecord } from "../../server/src/agents/types.js";
import { Api, clickText, clickWhere, has, inTitleBar, nodes, open, reporter, shot, sleep, until, type Rig, type SemNode } from "./lib.js";
import { composer, finishTurn, itemText, items, lastTurnEnd, send, turnEnds, userMessages, waitRunning } from "./flows.js";

// M5 收官验收（远程设备）：手动跑、永不进 CI。
// 前置：隔离实例（HOME=/tmp/fleet-l3/remote-home PORT=8898 pnpm start，data/devices 副本 + ~/.ssh 软链），
// 实例里的设备已能经真实 SSH 连上。REMOTE_WS 由本脚本播种文件，所以要求远端与本机是同一台机器（自连拓扑）；
// 换真远端时先在远端建好目录与文件，脚本只走 API 与 UI。结束时经 API 删掉验收产生的对话与机器人。
const REMOTE_WS = process.env.REMOTE_WS ?? "/tmp/fleet-l3/remote-ws";
const PNG_BASE64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";

const api = new Api();
const report = reporter("l3-remote");

interface DeviceView {
  id: string;
  name: string;
  status: string;
  detail?: string;
  localPort?: number;
}

const devices = async (): Promise<DeviceView[]> => (await api.get<{ devices: DeviceView[] }>("/api/devices/state")).devices;
const deviceById = async (id: string): Promise<DeviceView> => (await devices()).find((device) => device.id === id) ?? { id, name: id, status: "missing" };

function seed(): void {
  fs.mkdirSync(REMOTE_WS, { recursive: true });
  fs.writeFileSync(path.join(REMOTE_WS, "README.md"), "# 远端工作区\n\n这份文件在远程主机上。\n");
  fs.writeFileSync(path.join(REMOTE_WS, "pixel.png"), Buffer.from(PNG_BASE64, "base64"));
}

async function ensureRemoteWorkspace(deviceId: string): Promise<WorkspaceRecord> {
  const existing = (await api.state()).workspaces.find((workspace) => workspace.path === REMOTE_WS && (workspace as { deviceId?: string }).deviceId === deviceId);
  if (existing !== undefined) return existing;
  const added = await api.post<{ workspace?: WorkspaceRecord; error?: string }>("/api/agents/workspace/add", { path: REMOTE_WS, deviceId });
  if (added.workspace === undefined) throw new Error(`远程机器人未创建：${added.error ?? ""}`);
  return added.workspace;
}

// 机器人行按几何找（与 l3-workbench 同一套侧栏布局）
const botRows = (list: SemNode[]): SemNode[] => list.filter((node) => node.x >= 41 && node.x < 60 && node.w >= 180 && node.w <= 200 && node.h >= 50 && node.h <= 66 && node.y > 130);
const firstLine = (node: SemNode): string => (node.label || node.text).split("\n")[0]?.trim() ?? "";

let failed = 0;
async function step(page: Rig["page"], name: string, run: () => Promise<void>): Promise<void> {
  try {
    await run();
  } catch (error) {
    await shot(page, `l3-remote-fail-${String(++failed)}`);
    report.check(`${name}：流程中断`, false, error instanceof Error ? error.message : String(error));
  }
}

async function run(rig: Rig, device: DeviceView, workspace: WorkspaceRecord): Promise<void> {
  const { page } = rig;
  const current = (id: string) => api.snapshot(id);
  let conversationId = "";

  await step(page, "新建远程对话", async () => {
    const row = botRows(await nodes(page)).find((node) => firstLine(node) === workspace.name);
    if (row === undefined) throw new Error(`侧栏没有远程机器人「${workspace.name}」`);
    await page.mouse.click(row.x + 60, row.y + row.h / 2);
    // 机器人还没有对话：主区空态里的「新建对话」（y 在标题栏之下）开的是旧对话框；标题栏 [+] 同名但开的是全页新建对话
    const emptyState = (node: SemNode): boolean => node.x > 241 && node.y > 40 && has(node, "新建对话");
    await until(() => nodes(page), (list) => list.some(emptyState), 10_000, "空态出现新建对话");
    await clickWhere(page, emptyState);
    await sleep(700);
    // 打开 Agent 下拉：只该有远端主机的 Agent，没有 DSH，也没有本机「未检测到 CLI」的条目
    await clickText(page, "Claude Code", (node) => node.role === "button");
    await sleep(500);
    const menu = await nodes(page);
    report.check("新建对话框：只列远端主机的 Agent、没有 DSH 与本机条目", menu.some((node) => has(node, "Codex")) && menu.every((node) => !has(node, "DSH") && !has(node, "未检测到") && !has(node, "未安装")), menu.map((node) => node.text.trim()).filter((text) => text.length > 0 && text.length < 24).join(" | "));
    await shot(page, "l3-remote-01-dialog");
    // 再选一次同一个 Agent 关掉下拉（弹层开着时底下的控件不在语义树里，等它们回来再点「创建」）
    await clickWhere(page, (node) => node.role === "menuitem" && node.label.trim() === "Claude Code");
    await until(() => nodes(page), (list) => list.some((node) => node.text === "创建"), 5000, "对话框控件回到语义树");
    await clickText(page, "创建", (node) => node.w < 200 && node.h < 60);
    const state = await until(() => api.state(), (snapshot) => snapshot.conversations.some((record) => record.workspaceId === workspace.id), 15_000, "远程对话落库");
    const created = state.conversations.find((record) => record.workspaceId === workspace.id) as ConversationRecord;
    conversationId = created.id;
    report.check("对话建在远端：id 与 agentId 都带设备前缀", created.id.startsWith(`${device.id}:`) && created.agentId === `${device.id}:claude-code`, `${created.id} / ${created.agentId}`);
  });
  if (conversationId.length === 0) return;

  await step(page, "远程对话：发消息 → 流式 → 收尾", async () => {
    await send(rig, api, conversationId, "只回复两个字：收到");
    await waitRunning(api, conversationId);
    // 运行中输入框的占位提示会切到「回合运行中…」；回合很快结束时不强求看到
    const sawRunning = await until(
      async () => ({ label: (await composer(rig).getAttribute("aria-label")) ?? "", running: (await current(conversationId)).conversation.status === "running" }),
      (probe) => probe.label.startsWith("回合运行中") || !probe.running,
      8000,
      "运行中提示",
    );
    const snapshot = await finishTurn(rig, api, conversationId, 0, true);
    report.check("回合收尾：turn-end ok，时间线里有助手回复", lastTurnEnd(snapshot)?.status === "ok" && items(snapshot, "assistant").some((item) => itemText(item).includes("收到")), `运行中提示=${String(sawRunning.label.startsWith("回合运行中"))}`);
    await shot(page, "l3-remote-02-turn");
  });

  await step(page, "图片附件", async () => {
    const before = turnEnds(await current(conversationId));
    const image = path.join(REMOTE_WS, "pixel.png");
    const [chooser] = await Promise.all([page.waitForEvent("filechooser"), clickText(page, "添加附件", (node) => node.y > 700)]);
    await chooser.setFiles([image]);
    // 图片附件是缩略图、没有文件名文本：按「移除附件」钮认
    await until(() => nodes(page), (list) => list.some((node) => has(node, "移除附件")), 20_000, "待发区出现附件");
    await shot(page, "l3-remote-03-attachment");
    await send(rig, api, conversationId, "请用一句话描述这张图片。");
    const snapshot = await finishTurn(rig, api, conversationId, before, true);
    report.check("图片附件随消息发到远端并完成回合", (userMessages(snapshot).at(-1)?.attachments?.length ?? 0) === 1 && lastTurnEnd(snapshot)?.status === "ok");
  });

  await step(page, "远端文件树与预览", async () => {
    const tree = await api.post<{ entries?: { name: string }[] }>("/api/agents/fs/tree", { path: REMOTE_WS, deviceId: device.id });
    const read = await api.post<{ file?: { content?: string } }>("/api/agents/fs/read", { path: path.join(REMOTE_WS, "README.md"), deviceId: device.id });
    report.check("文件接口按 deviceId 落到远端", (tree.entries ?? []).some((entry) => entry.name === "README.md") && (read.file?.content ?? "").includes("远端工作区"));
    await clickText(page, "文件", (node) => node.x > 1000 && node.h < 40 && node.text === "文件");
    await until(() => nodes(page), (list) => list.some((node) => node.x > 1000 && node.h < 40 && has(node, "README.md")), 15_000, "远端文件树列出 README.md");
    await clickText(page, "README.md", (node) => node.x > 1000 && node.h < 40);
    const opened = await until(() => nodes(page), (list) => list.some((node) => inTitleBar(node) && node.text === "关闭预览"), 10_000, "预览打开");
    report.check("点远端文件：预览列显示远端文件内容", opened.some((node) => has(node, "这份文件在远程主机上")), opened.filter((node) => node.x > 1000).map((node) => node.text.trim()).filter((text) => text.length > 0).slice(0, 8).join(" | "));
    await shot(page, "l3-remote-04-file-preview");
    await clickText(page, "关闭预览", inTitleBar);
  });

  await step(page, "回合运行中 kill 隧道：退避重连、回合不死", async () => {
    const before = turnEnds(await current(conversationId));
    await send(rig, api, conversationId, "请运行 shell 命令 `sleep 12`，然后回复「完成」。");
    await waitRunning(api, conversationId, 1500);
    const oldPort = (await deviceById(device.id)).localPort;
    const failuresBefore = rig.apiFailures.length;
    const errorsBefore = rig.errors.length;
    const killedAt = Date.now();
    execFileSync("pkill", ["-f", `127.0.0.1:${String(oldPort)}:127.0.0.1`]);
    await until(() => deviceById(device.id), (view) => view.status !== "online", 10_000, "设备掉线");
    const back = await until(() => deviceById(device.id), (view) => view.status === "online" && view.localPort !== oldPort, 90_000, "设备重连");
    report.check("隧道被杀后自动退避重连（新本地端口）", back.localPort !== oldPort, `${String(Date.now() - killedAt)}ms，${String(oldPort)} → ${String(back.localPort)}`);
    const snapshot = await finishTurn(rig, api, conversationId, before, true);
    report.check("重连后原回合继续并收尾（远端进程没被隧道断开带走）", lastTurnEnd(snapshot)?.status === "ok" && turnEnds(snapshot) > before);
    const page1 = await nodes(page);
    report.check("页面事件流自动恢复（没有停在握手失败）", page1.every((node) => !has(node, "握手失败")) && (await composer(rig).count()) === 1);
    await shot(page, "l3-remote-05-reconnected");
    // 断连窗口里页面发出的请求会吃 409 / 503（设备重连中）：单独记账，不算走查失败
    const transient = rig.apiFailures.splice(failuresBefore);
    report.check("断连窗口内的页面 API 失败仅限 409 / 503", transient.every((entry) => /→ (409|503) /.test(entry)), transient.slice(0, 4));
    // 浏览器对每个非 2xx 响应都会记一条 console.error：窗口内只允许这类
    const transientErrors = rig.errors.splice(errorsBefore);
    report.check("断连窗口内的 console 错误仅限 409 / 503 资源加载失败", transientErrors.every((entry) => /Failed to load resource.*(409|503)/.test(entry)), transientErrors.slice(0, 4));
    rig.errors.push(...transientErrors.filter((entry) => !/Failed to load resource.*(409|503)/.test(entry)));
    const after = turnEnds(await current(conversationId));
    await send(rig, api, conversationId, "再回复两个字：好的");
    const second = await finishTurn(rig, api, conversationId, after, true);
    report.check("重连后可继续对话", lastTurnEnd(second)?.status === "ok" && items(second, "assistant").some((item) => itemText(item).includes("好的")));
  });

  await step(page, "runner 只监听回环且要令牌", async () => {
    const host = JSON.parse(fs.readFileSync(path.join(homedir(), ".dsh-fleet", "runner", "host.json"), "utf8")) as { port: number; token: string };
    const listening = execFileSync("lsof", ["-nP", `-iTCP:${String(host.port)}`, "-sTCP:LISTEN"], { encoding: "utf8" });
    // lsof 行尾是 `(LISTEN)` 状态，NAME 列在它前面
    const names = listening.split("\n").slice(1).filter((line) => line.length > 0).map((line) => line.split(/\s+/).at(-2) ?? "");
    report.check("runner 只监听 127.0.0.1", names.length > 0 && names.every((name) => name === `127.0.0.1:${String(host.port)}`), names.join(","));
    const anonymous = await fetch(`http://127.0.0.1:${String(host.port)}/api/agents/state`);
    const authed = await fetch(`http://127.0.0.1:${String(host.port)}/api/agents/state`, { headers: { "x-fleet-token": host.token } });
    await authed.arrayBuffer();
    report.check("runner 回环 API 不带令牌 401、带令牌 200", anonymous.status === 401 && authed.status === 200, `${String(anonymous.status)} / ${String(authed.status)}`);
  });
}

async function cleanup(workspace: WorkspaceRecord, conversationId: string): Promise<void> {
  if (conversationId.length > 0) {
    await api.post("/api/agents/conversation/delete", { conversationId });
    await until(() => api.state(), (state) => !state.conversations.some((record) => record.id === conversationId), 20_000, "对话删除").catch(() => undefined);
  }
  const removed = await api.post<{ ok?: boolean; error?: string }>("/api/agents/workspace/remove", { id: workspace.id });
  const left = (await api.state()).workspaces.some((item) => item.id === workspace.id);
  report.check("收尾：验收产生的对话与机器人已从远端删除", removed.ok === true && !left, removed.error);
}

async function main(): Promise<number> {
  const online = await until(devices, (list) => list.some((device) => device.status === "online"), 180_000, "设备上线");
  const device = online.find((item) => item.status === "online") as DeviceView;
  seed();
  const workspace = await ensureRemoteWorkspace(device.id);
  const rig = await open();
  try {
    await run(rig, device, workspace);
  } catch (error) {
    await shot(rig.page, "l3-remote-fail-main");
    report.check("场景执行无异常", false, error instanceof Error ? error.message : String(error));
  }
  const conversationId = ((await api.state()).conversations.find((record) => record.workspaceId === workspace.id) ?? { id: "" }).id;
  await cleanup(workspace, conversationId).catch((error: unknown) => report.check("收尾清理", false, String(error)));
  const code = await report.done(rig);
  await rig.browser.close();
  return code;
}

process.exitCode = await main();
