import http from "node:http";
import type { Locator } from "playwright";
import { BASE, clickWhere, sleep, textareaValues, typeIntoField, until, type Rig } from "./lib.js";

// DSH 会话的浏览器流程件。宿主事件不落盘、没有 HTTP 快照端点：状态随 SSE 首帧（kind=snapshot）下发，这里读一帧就断开
export interface DshEvent {
  type: string;
  seq?: number;
  time?: number;
  data?: Record<string, unknown>;
}

export interface DshQueuedMessage {
  id?: string;
  text?: string;
  content?: unknown;
}

export interface DshSnapshot {
  header: { id: string; cwd?: string; createdAt?: number };
  projections: { values: Record<string, unknown> };
  records: { event: DshEvent }[];
}

export const TURN_MS = 180_000;

export function readSnapshot(sessionId: string): Promise<DshSnapshot> {
  return new Promise((resolve, reject) => {
    const request = http.get(new URL(`/api/dsh/events?sessionId=${encodeURIComponent(sessionId)}`, BASE), (response) => {
      let buffer = "";
      response.setEncoding("utf8");
      response.on("data", (chunk: string) => {
        buffer += chunk;
        const start = buffer.indexOf("data: ");
        if (start < 0) return;
        const end = buffer.indexOf("\n", start);
        if (end < 0) return;
        try {
          resolve(JSON.parse(buffer.slice(start + 6, end)).snapshot as DshSnapshot);
        } catch (error) {
          reject(error);
        }
        response.destroy();
        request.destroy();
      });
    });
    request.on("error", reject);
    request.setTimeout(20_000, () => request.destroy(new Error("等待 DSH 快照超时")));
  });
}

// 输入框的 aria-label 是占位提示：空闲「给 DSH 发消息…」，运行中「回合运行中，发送将排队」
export const dshComposer = (rig: Rig): Locator => rig.page.locator('textarea[aria-label^="给 DSH"], textarea[aria-label^="回合运行中"]');

const data = (event: DshEvent): Record<string, unknown> => event.data ?? {};
const record = (value: unknown): Record<string, unknown> => (typeof value === "object" && value !== null ? (value as Record<string, unknown>) : {});
const string = (value: unknown): string => (typeof value === "string" ? value : "");

// 镜像 dsh_protocol.dart textOf：content 是字符串或 text 分块数组
export function textOf(content: unknown): string {
  if (typeof content === "string") return content;
  if (!Array.isArray(content)) return "";
  return content.flatMap((part) => (string(record(part).type) === "text" ? [string(record(part).text)] : [])).join("");
}

const events = (snapshot: DshSnapshot, type: string): DshEvent[] => snapshot.records.map((item) => item.event).filter((event) => event.type === type);
const count = (snapshot: DshSnapshot, type: string): number => events(snapshot, type).length;

export const turnStarts = (snapshot: DshSnapshot): number => count(snapshot, "turn/start");
export const turnEnds = (snapshot: DshSnapshot): number => count(snapshot, "turn/end");
export const running = (snapshot: DshSnapshot): boolean => turnStarts(snapshot) > turnEnds(snapshot);
export const cwd = (snapshot: DshSnapshot): string => string(snapshot.header.cwd);
export const title = (snapshot: DshSnapshot): string => string(snapshot.projections.values.title);
export const permission = (snapshot: DshSnapshot): string => string(record(snapshot.projections.values.permissions).currentValue);
export const userTexts = (snapshot: DshSnapshot): string[] =>
  events(snapshot, "user/message")
    .filter((event) => string(record(data(event).source).kind) !== "runtime-context")
    .map((event) => textOf(data(event).content));
export const assistantText = (snapshot: DshSnapshot): string =>
  events(snapshot, "assistant/message")
    .map((event) => textOf(record(data(event).message).content))
    .join("");
export const toolCalls = (snapshot: DshSnapshot): string[] => events(snapshot, "tool/call").map((event) => string(data(event).name));
export const approvals = (snapshot: DshSnapshot): string[] => events(snapshot, "approval/asked").map((event) => string(data(event).toolName));

export function lastTurnStatus(snapshot: DshSnapshot): string | undefined {
  const last = events(snapshot, "turn/end").at(-1);
  return last === undefined ? undefined : string(record(data(last).reason).kind);
}

export function queue(snapshot: DshSnapshot): string[] {
  const inbox = record(snapshot.projections.values.inbox);
  const items = (target: string): DshQueuedMessage[] => {
    const raw = inbox[target];
    return Array.isArray(raw) ? raw.map(record) : [];
  };
  return [...items("next-turn"), ...items("next-step")].map((item) => item.text ?? textOf(item.content));
}

// 经输入框发送：输入 → Enter → 等消息进宿主（运行中发送进 inbox 排队，此时等队列而不是等事件）
export async function send(rig: Rig, sessionId: string, text: string, options: { queued?: boolean } = {}): Promise<void> {
  await typeIntoField(rig.page, dshComposer(rig), text);
  await sleep(250);
  await rig.page.keyboard.press("Enter");
  await until(
    () => readSnapshot(sessionId),
    (snapshot) => (options.queued ? queue(snapshot).includes(text) : userTexts(snapshot).includes(text)),
    15_000,
    `${options.queued ? "消息进入排队" : "消息送达宿主"}（输入框内容：${JSON.stringify(await textareaValues(rig.page))}，API 失败：${JSON.stringify(rig.apiFailures.slice(-3))}）`,
  );
}

// 等回合收尾（turn/end 数超过 before）；approve = true 时沿途点掉审批卡
export async function waitTurnEnd(rig: Rig, sessionId: string, before: number, approve = false): Promise<DshSnapshot> {
  return until(
    async () => {
      if (approve) {
        await clickWhere(rig.page, (node) => node.text === "允许" || node.label === "允许", 500).catch(() => undefined);
      }
      return readSnapshot(sessionId);
    },
    (snapshot) => !running(snapshot) && turnEnds(snapshot) > before,
    TURN_MS,
    "DSH 回合结束",
  );
}

// 等到回合真的在跑（消息送达后 turn/start 才翻 running）
export async function waitRunning(sessionId: string, settleMs = 0): Promise<void> {
  await until(() => readSnapshot(sessionId), running, 15_000, "DSH 回合开始运行");
  if (settleMs > 0) {
    await sleep(settleMs);
    if (!running(await readSnapshot(sessionId))) throw new Error("回合在等待期间已结束");
  }
}

export const stop = (rig: Rig): Promise<unknown> => clickWhere(rig.page, (node) => node.text === "取消" && node.y > 700, 1500);
