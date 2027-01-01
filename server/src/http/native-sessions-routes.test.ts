import { appendFileSync, mkdirSync, mkdtempSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { settle } from "../agents/manager-fixture.js";
import type { ConversationRecord } from "../agents/types.js";
import { startAgentsServer } from "./agents-routes-fixture.js";
import { json, post, raw, SseReader } from "./http-fixture.js";

const cleanups: (() => Promise<void>)[] = [];
let homeTmp = "";
let claudeConfig = "";
let workspacePath = "";
const savedEnv = process.env.CLAUDE_CONFIG_DIR;

const SID = "11111111-1111-4111-8111-111111111111";

beforeEach(() => {
  homeTmp = mkdtempSync(join(tmpdir(), "native-route-"));
  claudeConfig = join(homeTmp, "claude");
  workspacePath = join(homeTmp, "ws");
  mkdirSync(workspacePath);
  process.env.CLAUDE_CONFIG_DIR = claudeConfig;
  cleanups.push(async () => rmSync(homeTmp, { recursive: true, force: true }));
});

afterEach(async () => {
  if (savedEnv === undefined) delete process.env.CLAUDE_CONFIG_DIR;
  else process.env.CLAUDE_CONFIG_DIR = savedEnv;
  for (const cleanup of cleanups.splice(0).reverse()) await cleanup();
});

function sessionFile(sessionId: string): string {
  const bucket = join(claudeConfig, "projects", workspacePath.replace(/[^a-zA-Z0-9]/g, "-"));
  mkdirSync(bucket, { recursive: true });
  return join(bucket, `${sessionId}.jsonl`);
}

function nativeLine(obj: Record<string, unknown>): string {
  return `${JSON.stringify(obj)}\n`;
}

function turnLines(prefix: string, prompt: string, reply: string): string {
  const ts = "2026-12-20T10:00:00.000Z";
  return (
    nativeLine({ type: "user", uuid: `${prefix}-u`, cwd: workspacePath, timestamp: ts, message: { content: prompt } }) +
    nativeLine({
      type: "assistant",
      uuid: `${prefix}-a`,
      cwd: workspacePath,
      timestamp: ts,
      message: { content: [{ type: "text", text: reply }, { type: "tool_use", id: `${prefix}-t`, name: "Bash", input: { command: "ls" } }] },
    }) +
    nativeLine({ type: "user", uuid: `${prefix}-r`, cwd: workspacePath, timestamp: ts, message: { content: [{ type: "tool_result", tool_use_id: `${prefix}-t`, content: "done" }] } })
  );
}

async function setupWorkspace() {
  const { base, ctx } = await startAgentsServer(cleanups);
  const added = await ctx.manager.addWorkspace(workspacePath);
  if (!added.ok) throw new Error(added.error);
  return { base, ctx, workspace: added.workspace };
}

describe("Claude 原生历史会话路由与增量同步", () => {
  it("list 过滤已被 fleet 对话占用的 sessionId，import 物化事件并按轮去重幂等", async () => {
    const { base, workspace } = await setupWorkspace();
    writeFileSync(sessionFile(SID), `${nativeLine({ type: "custom-title", customTitle: "历史重构会话" })}${turnLines("a", "帮我重构", "重构完成")}`);

    const listed = json((await post(base, "/api/agents/native-sessions/list", { workspaceId: workspace.id })).text);
    const sessions = listed.sessions as { sessionId: string; title: string }[];
    expect(sessions.map((s) => s.sessionId)).toEqual([SID]);
    expect(sessions[0]?.title).toBe("历史重构会话");

    const invalid = await post(base, "/api/agents/native-sessions/import", { workspaceId: workspace.id, sessionId: "../../etc/passwd" });
    expect(invalid.status).toBe(400);

    const imported = json((await post(base, "/api/agents/native-sessions/import", { workspaceId: workspace.id, sessionId: SID })).text);
    expect(imported.ok).toBe(true);
    const conv = imported.conversation as ConversationRecord;
    expect(conv.agentSessionRef).toBe(SID);
    expect(conv.kind).toBe("claude-code");
    expect(conv.status).toBe("idle");
    expect(conv.title).toBe("历史重构会话");

    const snapshot = json((await raw(base, "GET", `/api/agents/conversation?conversationId=${conv.id}`)).text);
    const events = snapshot.events as { at: string; event: { type: string; kind?: string } }[];
    expect(events.some((e) => e.event.type === "user-message")).toBe(true);
    expect(events.some((e) => e.event.kind === "tool")).toBe(true);
    expect(events.every((e) => e.at.startsWith("2026-12-20T10:00"))).toBe(true);
    const toolFinal = events.find((e) => e.event.type === "item-final" && JSON.stringify(e.event).includes('"output"'));
    expect(JSON.stringify(toolFinal)).toContain('"output":"done"');
    const items = (snapshot.timeline as { entries: { type: string }[] }).entries;
    expect(items.length).toBeGreaterThan(0);

    // 再次导入同 sessionId：返回同一 fleet 对话且不重复写事件
    const again = json((await post(base, "/api/agents/native-sessions/import", { workspaceId: workspace.id, sessionId: SID })).text);
    expect((again.conversation as ConversationRecord).id).toBe(conv.id);
    const snap2 = json((await raw(base, "GET", `/api/agents/conversation?conversationId=${conv.id}`)).text);
    expect((snap2.events as unknown[]).length).toBe(events.length);

    const afterList = json((await post(base, "/api/agents/native-sessions/list", { workspaceId: workspace.id })).text);
    expect(afterList.sessions).toEqual([]);
  });

  it("fleet 自己回合结束推进水位跳过自身原生行，打开 SSE 只自动导入外部新增回合", async () => {
    const { base, ctx, workspace } = await setupWorkspace();
    const file = sessionFile(SID);
    writeFileSync(file, turnLines("init", "最初的问题", "最初的回答"));
    const imported = json((await post(base, "/api/agents/native-sessions/import", { workspaceId: workspace.id, sessionId: SID })).text);
    const conv = imported.conversation as ConversationRecord;

    // 模拟 fleet 自己 --resume 跑了一轮并写入同一 JSONL，随后回合 turn-end 触发水位推进
    appendFileSync(file, turnLines("self", "fleet 自己发的问题", "fleet 自己跑的回复"));
    const running = { ...conv, status: "running" as const };
    await ctx.store.putConversation(running);
    await ctx.manager.repairStale();
    await settle();
    const afterFleet = ctx.store.getConversation(conv.id);
    expect(afterFleet?.nativeSource?.offset).toBe(statSync(file).size);

    // 外部终端后来追加的一轮应被下次打开 SSE 时的自动同步导入
    appendFileSync(file, turnLines("ext", "终端里追问的问题", "终端里的回答"));
    const ac = new AbortController();
    try {
      const reader = await SseReader.open(base, `/api/agents/events?conversationId=${conv.id}`, ac.signal);
      const frame = await reader.waitFor((f) => f.kind === "snapshot");
      const snapEvents = frame.events as { event: { type: string; text?: string } }[];
      const userTexts = snapEvents.filter((e) => e.event.type === "user-message").map((e) => e.event.text);
      expect(userTexts).toEqual(["最初的问题", "终端里追问的问题"]);
    } finally {
      ac.abort();
    }
  });
});
