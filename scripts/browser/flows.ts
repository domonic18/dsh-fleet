import type { Locator } from "playwright";
import type { ConversationSnapshot, TimelineItem } from "../../server/src/agents/conversation.js";
import type { DiffInfo, TurnEndEvent, UserMessageEvent, WorkspaceRecord } from "../../server/src/agents/types.js";
import { Api, clickWhere, sleep, typeIntoField, until, type Rig } from "./lib.js";

// 外部 Agent 对话的浏览器流程件：经输入框发送、等回合收尾、读时间线。场景脚本在 l3-*.ts
export const TURN_MS = 180_000;
export const DEMO_WS = process.env.DEMO_WS ?? "/tmp/fleet-l3/demo-ws";

export const items = (snapshot: ConversationSnapshot, kind: string): TimelineItem[] =>
  snapshot.timeline.entries.flatMap((entry) => (entry.type === "item" && entry.item.kind === kind ? [entry.item] : []));

export const itemText = (item: TimelineItem): string => (typeof item.text === "string" ? item.text : "");
export const diffOf = (item: TimelineItem): DiffInfo | undefined => (typeof item.diff === "object" && item.diff !== null ? (item.diff as DiffInfo) : undefined);
export const approvalChoice = (item: TimelineItem | undefined): string | undefined => {
  if (item === undefined) return undefined;
  const decision = item.decision as { optionId?: string } | undefined;
  return typeof decision?.optionId === "string" ? decision.optionId : undefined;
};

export function lastTurnEnd(snapshot: ConversationSnapshot): TurnEndEvent | undefined {
  for (let index = snapshot.events.length - 1; index >= 0; index--) {
    const event = snapshot.events[index]?.event;
    if (event?.type === "turn-end") return event;
  }
  return undefined;
}

export const turnEnds = (snapshot: ConversationSnapshot): number => snapshot.events.filter((record) => record.event.type === "turn-end").length;

export const userMessages = (snapshot: ConversationSnapshot): UserMessageEvent[] =>
  snapshot.events.flatMap((record) => (record.event.type === "user-message" ? [record.event] : []));

// 输入框的 aria-label 是占位提示：空闲「给 X 发消息…」，运行中「回合运行中，发送将排队」
export const composer = (rig: Rig): Locator => rig.page.locator('textarea[aria-label^="给 "], textarea[aria-label^="回合运行中"]');

export async function ensureWorkspace(api: Api, dir: string = DEMO_WS): Promise<WorkspaceRecord> {
  const existing = (await api.state()).workspaces.find((workspace) => workspace.path === dir);
  if (existing !== undefined) return existing;
  const added = await api.post<{ workspace?: WorkspaceRecord; error?: string }>("/api/agents/workspace/add", { path: dir });
  if (added.workspace === undefined) throw new Error(`工作区未创建：${added.error ?? ""}`);
  return added.workspace;
}

// 经输入框发送：输入 → Enter → 等消息落库（运行中发送会排队，此时等它进队列而不是等落库）
export async function send(rig: Rig, api: Api, conversationId: string, text: string, options: { queued?: boolean } = {}): Promise<void> {
  await typeIntoField(rig.page, composer(rig), text);
  await sleep(250);
  await rig.page.keyboard.press("Enter");
  await until(
    () => api.snapshot(conversationId),
    (snapshot) =>
      options.queued
        ? (snapshot.conversation.queued?.some((queued) => queued.text === text) ?? false)
        : snapshot.events.some((record) => record.event.type === "user-message" && record.event.text === text),
    15_000,
    options.queued ? "消息进入排队" : "消息落库",
  );
}

// 等回合收尾（turn-end 数超过 before）；approve = true 时沿途点掉审批卡
export async function finishTurn(rig: Rig, api: Api, conversationId: string, before: number, approve: boolean): Promise<ConversationSnapshot> {
  return until(
    async () => {
      const snapshot = await api.snapshot(conversationId);
      if (approve && snapshot.conversation.status === "running") {
        await clickWhere(rig.page, (node) => node.text === "允许" || node.label === "允许", 500).catch(() => undefined);
      }
      return api.snapshot(conversationId);
    },
    (snapshot) => snapshot.conversation.status !== "running" && turnEnds(snapshot) > before,
    TURN_MS,
    "回合结束",
  );
}

// 等到回合真的在跑（消息受理后 status 才翻 running；deltas 不落库，快照里看不到流式中的半截文本）
export async function waitRunning(api: Api, conversationId: string, settleMs = 0): Promise<void> {
  const snapshot = await until(() => api.snapshot(conversationId), (state) => state.conversation.status === "running", 15_000, "回合开始运行");
  if (settleMs > 0 && (await api.snapshot(conversationId)).conversation.status === "running") {
    await sleep(settleMs);
    if (snapshot.conversation.status !== "running") throw new Error("回合在等待期间已结束");
  }
}

export const stop = (rig: Rig): Promise<unknown> => clickWhere(rig.page, (node) => node.text === "取消" && node.y > 700, 1500);
