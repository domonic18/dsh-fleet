import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import type { AgentsManager } from "../server/src/agents/manager.js";
import { createAgentsService } from "../server/src/agents/service.js";
import type { BroadcastPayload, TranscriptRecord } from "../server/src/agents/types.js";

const TURN_END_TIMEOUT_MS = 10_000;
const DEAD_POLL_MS = 5_000;

interface SpawnRecord {
  pid: number;
  argv: string[];
}

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(`断言失败：${message}`);
  console.log(`ok    ${message}`);
}

function collect(manager: AgentsManager, conversationId: string): { payloads: BroadcastPayload[]; stop(): BroadcastPayload[] } {
  const payloads: BroadcastPayload[] = [];
  const unsubscribe = manager.subscribe(conversationId, (payload) => payloads.push(payload));
  return { payloads, stop: () => (unsubscribe(), payloads) };
}

function watchTurnSettled(manager: AgentsManager, conversationId: string): { done: Promise<void>; stop(): void } {
  let stop = (): void => {};
  const done = new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => {
      stop();
      reject(new Error(`${TURN_END_TIMEOUT_MS}ms 内回合未收尾`));
    }, TURN_END_TIMEOUT_MS);
    // turn-end 落库后同链还会写回 idle 状态，收到非 running 的 status 才算真正收尾
    const unsubscribe = manager.subscribe(conversationId, (payload) => {
      if (payload.kind === "status" && payload.conversation.status !== "running") {
        clearTimeout(timer);
        unsubscribe();
        resolve();
      }
    });
    stop = () => {
      clearTimeout(timer);
      unsubscribe();
    };
  });
  return { done, stop };
}

async function waitUntil(check: () => boolean, message: string, timeoutMs = DEAD_POLL_MS): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (check()) return;
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
  throw new Error(`等待超时：${message}`);
}

function isAlive(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

function spawns(stateDir: string): SpawnRecord[] {
  return readFileSync(join(stateDir, "spawns.jsonl"), "utf8")
    .split("\n")
    .filter((line) => line.length > 0)
    .map((line) => JSON.parse(line) as SpawnRecord);
}

function transcriptFiles(dataDir: string, conversationId: string): string[] {
  return readdirSync(join(dataDir, "transcript", conversationId)).sort();
}

function eventTypes(dataDir: string, conversationId: string, files: string[]): string[] {
  return files.map((file) => (JSON.parse(readFileSync(join(dataDir, "transcript", conversationId, file), "utf8")) as TranscriptRecord).event.type);
}

async function main(): Promise<void> {
  const root = mkdtempSync(join(tmpdir(), "agents-smoke-"));
  const stateDir = join(root, "state");
  mkdirSync(stateDir);
  process.env.FAKE_CLAUDE_DIR = stateDir;
  const fixture = fileURLToPath(new URL("./fixtures/claude-fixture.mjs", import.meta.url));
  const service = createAgentsService({
    dataDir: join(root, "agents"),
    configAgents: [
      { id: "fake-claude", kind: "claude-code", label: "Fake Claude", command: process.execPath, args: [fixture] },
      { id: "fake-stubborn", kind: "claude-code", label: "Fake Stubborn", command: process.execPath, args: [fixture, "stubborn"] },
    ],
    cancelGraceMs: 300,
  });
  const manager = service.manager;
  try {
    assert((await service.catalog()).find((item) => item.id === "fake-claude")?.available === true, "注入的假 Agent 通过可用性探测");

    const added = await manager.addWorkspace(root);
    if (!added.ok) throw new Error(`工作区未创建：${added.error}`);
    const created = await manager.createConversation({ workspaceId: added.workspace.id, agentId: "fake-claude" });
    if (!created.ok) throw new Error(`对话未创建：${created.error}`);
    const conversationId = created.conversation.id;

    // ① 同链保序：delta 晚于同 itemId 的 item-start
    const first = collect(manager, conversationId);
    const turn1 = watchTurnSettled(manager, conversationId);
    await manager.prompt(conversationId, { text: "你好 fleet" });
    await turn1.done;
    const firstPayloads = first.stop();
    const labels = firstPayloads.map((payload) => {
      if (payload.kind === "event") {
        const event = payload.event as { type: string; itemId?: string };
        return `${String(event.type)}:${event.itemId ?? ""}`;
      }
      return payload.kind === "delta" ? `delta:${payload.itemId}` : payload.kind;
    });
    const startIndex = labels.indexOf("item-start:m1b0");
    const deltaIndex = labels.indexOf("delta:m1b0");
    assert(startIndex > 0 && deltaIndex > startIndex, "流式 delta 晚于同 itemId 的 item-start 到达订阅方");

    // ② transcript 文件 seq 连续、事件序正确
    const files1 = transcriptFiles(service.dataDir, conversationId);
    assert(files1.join(",") === ["0000000001.json", "0000000002.json", "0000000003.json", "0000000004.json", "0000000005.json"].join(","), "transcript 文件按 seq 连续落盘");
    assert(
      eventTypes(service.dataDir, conversationId, files1).join(",") === "user-message,turn-start,item-start,item-final,turn-end",
      "回合一事件序正确（delta 只走广播不落库）",
    );

    // ③ snapshot 时间线含 user/assistant 全文，状态收尾 idle
    const snap1 = manager.snapshot(conversationId);
    assert(snap1?.conversation.status === "idle", "回合结束后对话状态收尾 idle");
    assert(snap1?.timeline.entries[0] !== undefined && snap1.timeline.entries[0]?.type === "user", "时间线首条是 user 消息");
    const userText = snap1?.timeline.entries[0]?.type === "user" ? snap1.timeline.entries[0].text : "";
    assert(userText === "你好 fleet", "时间线保留 user 消息全文");
    const assistantItem = snap1?.timeline.entries.find((entry) => entry.type === "item" && entry.item.kind === "assistant");
    assert(assistantItem?.type === "item" && assistantItem.item.text === "回声：你好 fleet" && assistantItem.item.status === "done", "时间线含 assistant 全文且条目 done");
    assert(manager.snapshot(conversationId, 3)?.events.map((record) => record.seq).join(",") === "4,5", "snapshot since 过滤按 seq 生效");
    const turnEnd = snap1?.events.find((record) => record.event.type === "turn-end")?.event;
    assert(
      turnEnd?.type === "turn-end" &&
        JSON.stringify(turnEnd.usage) ===
          JSON.stringify({ durationMs: 1200, inputTokens: 100, outputTokens: 20, cacheReadTokens: 30, cacheCreationTokens: 10, costUsd: 0.004 }),
      "turn-end 携带 result 帧的 usage 统计",
    );

    // ④ 二回合 pid 不变、dispose 后重建带 --resume、seq 续号
    const turn2 = watchTurnSettled(manager, conversationId);
    await manager.prompt(conversationId, { text: "第二回合" });
    await turn2.done;
    assert(spawns(stateDir).length === 1, "二回合复用同一进程（未重新 spawn）");
    assert(manager.snapshot(conversationId)?.conversation.agentSessionRef === "fake-session-1", "session_id 经 meta 写回对话记录");
    manager.dispose();
    await waitUntil(() => !isAlive(spawns(stateDir)[0]?.pid ?? -1), "dispose 后首个进程消亡");
    const turn3 = watchTurnSettled(manager, conversationId);
    await manager.prompt(conversationId, { text: "重开" });
    await turn3.done;
    const spawnRecords = spawns(stateDir);
    assert(spawnRecords.length === 2, "dispose 后下一回合重新拉起进程");
    const respawnArgv = spawnRecords[1]?.argv ?? [];
    assert(respawnArgv.includes("--resume") && respawnArgv.includes("fake-session-1"), "重建进程带 --resume <session_id> 传参");
    const files3 = transcriptFiles(service.dataDir, conversationId);
    assert(files3.length === 15 && files3[14] === "0000000015.json", "三回合 transcript seq 连续续号");

    // ⑤ stubborn 忽略 interrupt → 宽限后 turn-end cancelled + 进程消亡
    const stubborn = await manager.createConversation({ workspaceId: added.workspace.id, agentId: "fake-stubborn" });
    if (!stubborn.ok) throw new Error(`stubborn 对话未创建：${stubborn.error}`);
    const stubbornId = stubborn.conversation.id;
    const hanging = collect(manager, stubbornId);
    await manager.prompt(stubbornId, { text: "挂起" });
    await waitUntil(() => hanging.payloads.some((payload) => payload.kind === "delta"), "stubborn 流出首段 delta", TURN_END_TIMEOUT_MS);
    const stubbornPid = spawns(stateDir).at(-1)?.pid ?? -1;
    assert(manager.cancel(stubbornId).ok, "运行中回合受理取消");
    await waitUntil(
      () => hanging.payloads.some((payload) => payload.kind === "status" && payload.conversation.status === "idle"),
      "宽限后回合收尾",
      TURN_END_TIMEOUT_MS,
    );
    hanging.stop();
    assert(
      hanging.payloads.some((payload) => payload.kind === "event" && payload.event.type === "turn-end" && payload.event.status === "cancelled"),
      "宽限后落了 turn-end cancelled",
    );
    assert(manager.snapshot(stubbornId)?.conversation.status === "idle", "取消后对话状态收尾 idle");
    await waitUntil(() => !isAlive(stubbornPid), "未响应取消的进程在宽限后被终止");

    // ⑥ dispose 杀掉全部残余进程
    const respawnPid = spawnRecords[1]?.pid ?? -1;
    assert(isAlive(respawnPid), "复用进程在 dispose 前仍存活");
    manager.dispose();
    await waitUntil(() => !isAlive(respawnPid), "dispose 杀掉全部残余进程");

    console.log("agents-smoke ok");
  } finally {
    manager.dispose();
    rmSync(root, { recursive: true, force: true });
  }
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : error);
  process.exit(1);
});
