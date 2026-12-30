// L2 冒烟：HTTP + SSE 全回路（假 Agent approve 模式，零凭据、无需真实 CLI）。
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { request as httpRequest } from "node:http";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createAgentsService } from "../server/src/agents/service.js";
import type { TimelineItem } from "../server/src/agents/conversation.js";
import type { ConversationRecord, WorkspaceRecord } from "../server/src/agents/types.js";
import { createFleetServer, listen } from "../server/src/server.js";
import { fileOpsSmoke } from "./smoke/file-ops.js";

const TURN_TIMEOUT_MS = 10_000;

type Frame = Record<string, unknown>;

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(`断言失败：${message}`);
  console.log(`ok    ${message}`);
}

function raw(base: URL, method: string, path: string, headers: Record<string, string> = {}, body?: string): Promise<{ status: number; text: string }> {
  return new Promise((resolve, reject) => {
    const request = httpRequest({ hostname: "127.0.0.1", port: base.port, method, path, headers }, (response) => {
      let text = "";
      response.setEncoding("utf8");
      response.on("data", (chunk: string) => {
        text += chunk;
      });
      response.on("end", () => {
        resolve({ status: response.statusCode ?? 0, text });
      });
    });
    request.on("error", reject);
    request.end(body);
  });
}

function post(base: URL, path: string, body: unknown, contentType = "application/json"): Promise<{ status: number; text: string }> {
  return raw(base, "POST", path, { "content-type": contentType }, JSON.stringify(body));
}

function json(text: string): Record<string, unknown> {
  return JSON.parse(text) as Record<string, unknown>;
}

function label(frame: Frame): string {
  if (frame.kind === "event") {
    const event = frame.event as Record<string, unknown>;
    const parts = ["event", String(event.type)];
    for (const key of ["itemId", "kind", "status"]) {
      if (typeof event[key] === "string") parts.push(event[key]);
    }
    return parts.join(":");
  }
  if (frame.kind === "delta") return `delta:${String(frame.itemId)}`;
  if (frame.kind === "status") return `status:${String((frame.conversation as { status: string }).status)}`;
  if (frame.kind === "notice") return `notice:${String(frame.text)}`;
  return String(frame.kind);
}

// 期望标签按相对顺序出现（允许中间夹无关帧，如 meta 引发的 status）
function assertInOrder(labels: string[], expected: string[], message: string): void {
  let cursor = 0;
  for (const entry of labels) {
    if (entry === expected[cursor]) cursor += 1;
    if (cursor === expected.length) break;
  }
  assert(cursor === expected.length, message);
}

class SseClient {
  private readonly frames: Frame[] = [];
  private buffer = "";
  private readonly decoder = new TextDecoder();
  private readonly controller = new AbortController();
  private reader: ReadableStreamDefaultReader<Uint8Array> | undefined;

  private constructor(private readonly url: URL) {}

  static async open(base: URL, conversationId: string): Promise<SseClient> {
    const client = new SseClient(new URL(`/api/agents/events?conversationId=${encodeURIComponent(conversationId)}`, base));
    const response = await fetch(client.url, { signal: client.controller.signal });
    const reader = response.body?.getReader();
    if (reader === undefined) throw new Error("SSE 无响应体");
    client.reader = reader;
    return client;
  }

  labels(): string[] {
    return this.frames.map((frame) => label(frame));
  }

  stop(): void {
    this.controller.abort();
  }

  async waitFor(predicate: (frame: Frame) => boolean, message: string): Promise<Frame> {
    const existing = this.frames.find(predicate);
    if (existing !== undefined) return existing;
    const reader = this.reader;
    if (reader === undefined) throw new Error("SSE 未连接");
    const timer = setTimeout(() => this.controller.abort(), TURN_TIMEOUT_MS);
    try {
      for (;;) {
        const { done, value } = await reader.read();
        if (done === true) throw new Error(`SSE 流提前结束：${message}`);
        this.buffer += this.decoder.decode(value, { stream: true });
        for (;;) {
          const index = this.buffer.indexOf("\n\n");
          if (index === -1) break;
          const block = this.buffer.slice(0, index);
          this.buffer = this.buffer.slice(index + 2);
          const line = block.split("\n").find((candidate) => candidate.startsWith("data: "));
          if (line === undefined) continue;
          const frame = json(line.slice("data: ".length));
          this.frames.push(frame);
          if (predicate(frame)) return frame;
        }
      }
    } catch (error) {
      if (this.controller.signal.aborted && !String(error).includes("提前结束")) {
        throw new Error(`等待 SSE 帧超时：${message}`, { cause: error });
      }
      throw error;
    } finally {
      clearTimeout(timer);
    }
  }
}

function timelineItems(snapshot: Record<string, unknown>): TimelineItem[] {
  const timeline = snapshot.timeline as { entries: { type: string; item?: TimelineItem }[] };
  return timeline.entries.filter((entry) => entry.type === "item").map((entry) => entry.item as TimelineItem);
}

async function main(): Promise<void> {
  const root = mkdtempSync(join(tmpdir(), "fleet-smoke-"));
  const fixture = fileURLToPath(new URL("./fixtures/fake-claude.mjs", import.meta.url));
  mkdirSync(join(root, "fake"));
  process.env.FAKE_CLAUDE_DIR = join(root, "fake");
  const service = createAgentsService({
    dataDir: join(root, "agents"),
    configAgents: [{ id: "fake-approve", kind: "claude-code", label: "Fake Approve", command: process.execPath, args: [fixture, "approve"], models: ["fake-a", "fake-b"] }],
    cancelGraceMs: 300,
  });
  const bareServer = createFleetServer();
  const server = createFleetServer({ agents: service });
  let sse: SseClient | undefined;
  try {
    const bareBase = await listen(bareServer);

    // ① 裸 server（未注入 agents）→ 503 信封
    const bareState = await raw(bareBase, "GET", "/api/agents/state");
    assert(bareState.status === 503 && json(bareState.text).error === "外部 Agent 服务未启用", "① 未注入 agents 时 /api/agents 返回 503");

    // ② 无静态构建 → 提示文本
    const index = await raw(bareBase, "GET", "/");
    assert(index.status === 200 && index.text.includes("make app-build"), "② 无 Flutter 构建时首页返回构建提示");

    // ③ 伪 Host → 403
    const evil = await raw(bareBase, "GET", "/api/healthz", { host: "evil.example" });
    assert(evil.status === 403, "③ 非本机 Host 头被 403 拒绝");

    const base = await listen(server);

    // ④⑤ body 守卫
    assert((await post(base, "/api/agents/workspace/add", { path: root }, "text/plain")).status === 415, "④ text/plain 请求被 415 拒绝");
    assert((await raw(base, "POST", "/api/agents/workspace/add", { "content-type": "application/json" }, "{bad")).status === 400, "⑤ 坏 JSON 被 400 拒绝");

    // ⑥⑦⑧ workspace/fs/conversation
    const added = json((await post(base, "/api/agents/workspace/add", { path: root })).text);
    assert(added.ok === true, "⑥ workspace/add 登记工作区");
    const workspaceId = String((added.workspace as { id: string }).id);
    const listing = json((await post(base, "/api/agents/fs/list", { path: tmpdir() })).text);
    assert(listing.ok === true && Array.isArray(listing.dirs), "⑦ fs/list 列出子目录");
    const created = json(
      (await post(base, "/api/agents/conversation/create", { workspaceId, agentId: "fake-approve" })).text,
    );
    const conversationId = String((created.conversation as ConversationRecord).id);
    assert(created.ok === true, "⑧ conversation/create 建对话");
    let state = json((await raw(base, "GET", "/api/agents/state")).text);

    // ⑨ SSE 首帧 snapshot
    sse = await SseClient.open(base, conversationId);
    const first = await sse.waitFor((frame) => frame.kind === "snapshot", "首帧 snapshot");
    assert(sse.labels()[0] === "snapshot" && first.lastSeq === 0, "⑨ SSE 首帧为 snapshot 且 lastSeq 为 0");

    // ⑩ prompt → approval pending 帧序
    assert(json((await post(base, "/api/agents/conversation/prompt", { conversationId, text: "审批一下" })).text).ok === true, "⑩a prompt 受理");
    await sse.waitFor((frame) => label(frame) === "event:item-start:approval-approval-1:approval:pending", "approval pending");
    assertInOrder(
      sse.labels(),
      ["status:running", "event:user-message", "event:turn-start", "event:item-start:approval-approval-1:approval:pending"],
      "⑩ 帧序 status(running)→user-message→turn-start→item-start(approval,pending)",
    );
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    assert(
      (state.pendingRequests as Record<string, number>)[conversationId] === 1,
      "⑩b state.pendingRequests 计入待审批",
    );

    // ⑪ respond allow → item-final resolved
    const responded = json(
      (await post(base, "/api/agents/conversation/respond", { conversationId, requestId: "approval-1", decision: { optionId: "allow" } })).text,
    );
    assert(responded.ok === true, "⑪a respond allow 受理");
    await sse.waitFor((frame) => label(frame) === "event:item-final:approval-approval-1", "approval resolved");
    assert(sse.labels().includes("event:item-final:approval-approval-1"), "⑪b 审批条目收尾 resolved");

    // ⑫⑬ delta 保序 + 回合收尾
    await sse.waitFor((frame) => frame.kind === "status" && label(frame) === "status:idle", "回合收尾 idle");
    const labels = sse.labels();
    const assistantStart = labels.findIndex((entry) => entry.startsWith("event:item-start:") && entry.endsWith(":assistant"));
    const firstDelta = labels.findIndex((entry) => entry.startsWith("delta:"));
    assert(assistantStart > 0 && firstDelta > assistantStart, "⑫ 流式 delta 晚于 assistant item-start（保序回归）");
    assertInOrder(labels, ["event:turn-end:ok", "status:idle"], "⑬ turn-end ok 后状态收尾 idle");
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    const afterTurn = (state.conversations as ConversationRecord[]).find((record) => record.id === conversationId);
    assert(
      (state.pendingRequests as Record<string, number>)[conversationId] === undefined &&
        afterTurn?.lastSeenAt === afterTurn?.createdAt &&
        (afterTurn?.lastSeenAt ?? "") < (afterTurn?.updatedAt ?? ""),
      "⑬b 收尾后 pendingRequests 清零，且 lastSeenAt 落后 updatedAt（未读）",
    );

    // ⑬c markSeen：lastSeenAt 追平 updatedAt，state 反映已读
    const seen = json((await post(base, "/api/agents/conversation/markSeen", { conversationId })).text);
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    const seenRecord = (state.conversations as ConversationRecord[]).find((record) => record.id === conversationId);
    assert(
      seen.ok === true &&
        (seen.conversation as ConversationRecord).lastSeenAt === seenRecord?.updatedAt &&
        seenRecord?.lastSeenAt === seenRecord?.updatedAt,
      "⑬c markSeen 后 lastSeenAt 追平 updatedAt",
    );

    // ⑭ 快照含 resolved 审批 + assistant 全文
    const snapshot = json((await raw(base, "GET", `/api/agents/conversation?conversationId=${conversationId}`)).text);
    const items = timelineItems(snapshot);
    const approval = items.find((item) => item.kind === "approval");
    const decision = approval?.decision as { optionId?: string } | undefined;
    assert(approval?.status === "resolved" && decision?.optionId === "allow", "⑭a 快照含 resolved 审批与 allow 决定");
    const assistant = items.find((item) => item.kind === "assistant");
    assert(assistant?.text === "已批准：审批一下" && assistant.status === "done", "⑭b 快照含 assistant 全文且 done");

    // ⑮ workspace update 排序 + conversation pin + models 静态目录
    const second = json((await post(base, "/api/agents/workspace/add", { path: tmpdir() })).text);
    const secondId = String((second.workspace as { id: string }).id);
    const grouped = json((await post(base, "/api/agents/workspace/update", { id: secondId, group: "冒烟组" })).text);
    assert((grouped.workspace as WorkspaceRecord).group === "冒烟组", "⑮a workspace/update 设置分组");
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    let order = (state.workspaces as WorkspaceRecord[]).map((record) => record.id);
    assert(order[0] === secondId && order[1] === workspaceId, "⑮b 分组工作区排在未分组之前");
    assert(json((await post(base, "/api/agents/workspace/update", { id: workspaceId, pinned: true })).text).ok === true, "⑮c workspace/update 置顶");
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    order = (state.workspaces as WorkspaceRecord[]).map((record) => record.id);
    assert(order[0] === workspaceId, "⑮d 置顶工作区排在最前");
    const beforePin = (state.conversations as ConversationRecord[]).find((record) => record.id === conversationId)?.updatedAt;
    const pinned = json((await post(base, "/api/agents/conversation/pin", { conversationId, pinned: true })).text);
    const pinnedRecord = pinned.conversation as ConversationRecord;
    assert(pinnedRecord.pinned === true && pinnedRecord.updatedAt === beforePin, "⑮e conversation/pin 置顶且不动 updatedAt");
    const models = json((await post(base, "/api/agents/models", { agentId: "fake-approve" })).text);
    assert(
      models.ok === true && JSON.stringify(models.models) === JSON.stringify([{ id: "fake-a" }, { id: "fake-b" }]),
      "⑮f models 返回配置的静态目录",
    );

    // ⑯ rename + 软删 → notice → 快照 404 → restore 撤销
    const renamed = json((await post(base, "/api/agents/conversation/rename", { conversationId, title: "冒烟对话" })).text);
    assert((renamed.conversation as ConversationRecord).title === "冒烟对话", "⑯a rename 生效");
    assert(json((await post(base, "/api/agents/conversation/delete", { conversationId })).text).ok === true, "⑯b delete 受理（软删）");
    await sse.waitFor((frame) => frame.kind === "notice" && frame.text === "对话已删除", "删除 notice");
    assert((await raw(base, "GET", `/api/agents/conversation?conversationId=${conversationId}`)).status === 404, "⑯c 删除后快照 404");
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    assert((state.conversations as ConversationRecord[]).every((record) => record.id !== conversationId), "⑯d 软删后 state 不含该对话");
    const restoredConversation = json((await post(base, "/api/agents/conversation/restore", { conversationId })).text);
    assert(restoredConversation.ok === true && (restoredConversation.conversation as ConversationRecord).title === "冒烟对话", "⑯e restore 撤销删除");
    assert((await raw(base, "GET", `/api/agents/conversation?conversationId=${conversationId}`)).status === 200, "⑯f 撤销后快照 200");

    // ⑰ healthz
    const health = json((await raw(base, "GET", "/api/healthz")).text);
    assert(health.ok === true, "⑰ healthz 正常");

    // ⑱ agent 目录：覆盖默认模型/权限 → 目录透传 → 驱动参数生效（对话记录不落默认值）→ 删除恢复
    const directory = json((await raw(base, "GET", "/api/agents/directory")).text);
    assert(directory.ok === true && Array.isArray(directory.userIds) && directory.userIds.length === 0, "⑱a directory 初始无自定义条目");
    const savedAgent = json(
      (
        await post(base, "/api/agents/directory/save", {
          id: "fake-approve",
          label: "Fake Approve",
          command: process.execPath,
          args: [fixture, "approve"],
          defaultModel: "sonnet",
          defaultPermissionMode: "plan",
        })
      ).text,
    );
    assert(savedAgent.ok === true && (savedAgent.agent as { defaultModel?: string }).defaultModel === "sonnet", "⑱b directory/save 覆盖默认模型");
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    const savedCatalog = (state.catalog as { id: string; defaultModel?: string }[]).find((item) => item.id === "fake-approve");
    assert(savedCatalog?.defaultModel === "sonnet" && state.dataDir === join(root, "agents"), "⑱c state.catalog 透传默认模型且含 dataDir");
    const defaultConversation = String(
      (json((await post(base, "/api/agents/conversation/create", { workspaceId, agentId: "fake-approve" })).text).conversation as ConversationRecord).id,
    );
    sse?.stop();
    sse = await SseClient.open(base, defaultConversation);
    await sse.waitFor((frame) => frame.kind === "snapshot", "默认模型对话 snapshot");
    assert(json((await post(base, "/api/agents/conversation/prompt", { conversationId: defaultConversation, text: "默认模型" })).text).ok === true, "⑱d 默认模型对话 prompt 受理");
    await sse.waitFor((frame) => frame.kind === "event" && label(frame).startsWith("event:item-start:approval"), "默认模型对话审批卡");
    const spawns = readFileSync(join(root, "fake", "spawns.jsonl"), "utf8").trim().split("\n").map((line) => json(line) as { argv: string[] });
    const argv = spawns[spawns.length - 1]?.argv ?? [];
    assert(argv.includes("--model") && argv[argv.indexOf("--model") + 1] === "sonnet", "⑱e 驱动参数带 --model sonnet");
    assert(argv.includes("--permission-mode") && argv[argv.indexOf("--permission-mode") + 1] === "plan", "⑱f 驱动参数带 --permission-mode plan");
    assert(json((await post(base, "/api/agents/conversation/respond", { conversationId: defaultConversation, requestId: "approval-1", decision: { optionId: "allow" } })).text).ok === true, "⑱g 审批放行");
    await sse.waitFor((frame) => frame.kind === "status" && label(frame) === "status:idle", "默认模型对话收尾 idle");
    const defaultSnapshot = json((await raw(base, "GET", `/api/agents/conversation?conversationId=${defaultConversation}`)).text);
    const defaultRecord = defaultSnapshot.conversation as ConversationRecord;
    assert(defaultRecord.model === undefined && defaultRecord.permissionMode === undefined, "⑱h 默认值不写回对话记录");
    assert(json((await post(base, "/api/agents/directory/remove", { id: "fake-approve" })).text).ok === true, "⑱i directory/remove 恢复默认");
    state = json((await raw(base, "GET", "/api/agents/state")).text);
    const restoredCatalog = (state.catalog as { id: string; defaultModel?: string }[]).find((item) => item.id === "fake-approve");
    assert(restoredCatalog?.defaultModel === undefined, "⑱j 删除后目录恢复 env 配置");

    // ⑲ 附件：上传 → GET 字节一致 → prompt 带 id → 驱动收到路径行 + 图片块 → 事件只落元数据 → 软删保留目录 → 撤销恢复 → 到期清理硬删
    const attachmentConversation = String(
      (json((await post(base, "/api/agents/conversation/create", { workspaceId, agentId: "fake-approve" })).text).conversation as ConversationRecord).id,
    );
    const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x01, 0x02, 0x03]);
    const upload = async (name: string, mimeType: string, bytes: Buffer) =>
      json((await post(base, "/api/agents/attachment/upload", { conversationId: attachmentConversation, name, mimeType, data: bytes.toString("base64") })).text).attachment as { id: string };
    const image = await upload("shot.png", "image/png", png);
    const file = await upload("notes.txt", "text/plain", Buffer.from("hi"));
    const attachmentUrl = new URL(`/api/agents/attachment?conversationId=${attachmentConversation}&id=${image.id}`, base);
    const fetched = await fetch(attachmentUrl);
    assert(fetched.status === 200 && Buffer.from(await fetched.arrayBuffer()).equals(png), "⑲a 上传后 GET 字节一致");
    sse?.stop();
    sse = await SseClient.open(base, attachmentConversation);
    await sse.waitFor((frame) => frame.kind === "snapshot", "附件对话 snapshot");
    assert(json((await post(base, "/api/agents/conversation/prompt", { conversationId: attachmentConversation, text: "看看", attachmentIds: [image.id, file.id] })).text).ok === true, "⑲b 带 attachmentIds 的 prompt 受理");
    const userFrame = await sse.waitFor((frame) => label(frame) === "event:user-message", "附件对话 user-message");
    const metas = (userFrame.event as { attachments: { id: string; kind: string }[] }).attachments;
    assert(metas.map((meta) => `${meta.id}:${meta.kind}`).join() === `${image.id}:image,${file.id}:file`, "⑲c user-message 只落附件元数据");
    await sse.waitFor((frame) => label(frame).startsWith("event:item-start:approval"), "附件对话审批卡");
    assert(json((await post(base, "/api/agents/conversation/respond", { conversationId: attachmentConversation, requestId: "approval-1", decision: { optionId: "allow" } })).text).ok === true, "⑲d 审批放行");
    await sse.waitFor((frame) => frame.kind === "status" && label(frame) === "status:idle", "附件对话收尾 idle");
    const logged = readFileSync(join(root, "fake", "spawns.jsonl"), "utf8").trim().split("\n").map((line) => json(line) as { content?: { type: string; text?: string; source?: { media_type?: string; data?: string } }[] });
    const blocks = logged.findLast((entry) => entry.content !== undefined)?.content ?? [];
    assert(blocks[0]?.text === `看看\nAttached file: ${join(root, "agents", "attachments", attachmentConversation, `${file.id}-notes.txt`)}`, "⑲e 文本块带暂存路径行");
    assert(blocks[1]?.type === "image" && blocks[1]?.source?.media_type === "image/png" && blocks[1]?.source?.data === png.toString("base64"), "⑲f 图片块 base64 内联");
    assert(json((await post(base, "/api/agents/conversation/delete", { conversationId: attachmentConversation })).text).ok === true, "⑲g 软删对话");
    const attachmentDir = join(root, "agents", "attachments", attachmentConversation);
    assert(existsSync(attachmentDir), "⑲h 软删后暂存目录保留给撤销窗");
    assert((await fetch(attachmentUrl)).status === 404, "⑲i 软删后附件 GET 404");
    assert(json((await post(base, "/api/agents/conversation/restore", { conversationId: attachmentConversation })).text).ok === true, "⑲j restore 撤销删除");
    assert((await fetch(attachmentUrl)).status === 200, "⑲k 撤销后附件恢复可取");
    assert(json((await post(base, "/api/agents/conversation/delete", { conversationId: attachmentConversation })).text).ok === true, "⑲l 再次软删");
    const purged = await service.manager.purgeExpired(0);
    assert(purged === 1 && !existsSync(attachmentDir), "⑲m 到期清理硬删并清暂存目录");
    assert((await post(base, "/api/agents/conversation/restore", { conversationId: attachmentConversation })).status === 404, "⑲n 硬删后不可撤销");

    // ⑳ 机器人目录内的文件读写：新建 → 读取 → 重命名 → 删除进回收站 → 撤销；目录之外 403
    const outside = join(mkdtempSync(join(tmpdir(), "fleet-smoke-outside-")), "secret.txt");
    writeFileSync(outside, "s");
    // ⑮ 登记过整个临时目录：先注销它，临时目录下的 outside 才算机器人目录之外
    assert(json((await post(base, "/api/agents/workspace/remove", { id: secondId })).text).ok === true, "⑳i 注销临时目录工作区");
    await fileOpsSmoke((path, body) => post(base, path, body), json, assert, root, outside);
    rmSync(dirname(outside), { recursive: true, force: true });

    console.log("fleet-smoke ok");
  } finally {
    sse?.stop();
    service.manager.dispose();
    await new Promise((resolve) => server.close(() => resolve(null)));
    await new Promise((resolve) => bareServer.close(() => resolve(null)));
    rmSync(root, { recursive: true, force: true });
  }
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : error);
  process.exit(1);
});
