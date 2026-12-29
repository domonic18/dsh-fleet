import { describe, expect, it } from "vitest";
import { AGENTS, eventsOf, setup, settle, workspaceAndConversation } from "./manager-fixture.js";
import { workspaceId } from "./store-records.js";
import type { BroadcastPayload } from "./types.js";

describe("agents manager workspaces", () => {
  it("adds, dedupes and sorts workspaces", async () => {
    const ctx = setup();
    const added = await ctx.manager.addWorkspace("/tmp/alpha/");
    expect(added).toMatchObject({ ok: true, workspace: { path: "/tmp/alpha", name: "alpha" } });
    expect(added.workspace?.id).toBe(workspaceId("/tmp/alpha"));
    expect(await ctx.manager.addWorkspace("/tmp/alpha")).toMatchObject({ ok: true, existing: true });
    expect(await ctx.manager.addWorkspace("relative/path")).toEqual({ ok: false, error: "路径须为绝对路径" });
    await ctx.manager.addWorkspace("/tmp/beta");
    expect(ctx.manager.listWorkspaces().map((w) => w.path)).toEqual(["/tmp/alpha", "/tmp/beta"]);
  });

  it("removes a workspace together with its conversations and runtime", async () => {
    const ctx = setup();
    const { workspace, conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    await settle();
    expect(await ctx.manager.removeWorkspace(workspace.id)).toEqual({ ok: true });
    expect(ctx.store.listConversations()).toEqual([]);
    expect(ctx.store.listEvents(conversation.id)).toEqual([]);
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    expect(await ctx.manager.removeWorkspace(workspace.id)).toEqual({ ok: false, error: "工作区不存在", notFound: true });
  });

  it("reports workspace write and delete failures", async () => {
    const failing = setup();
    failing.tables.workspaces.put = async () => {
      throw new Error("x");
    };
    expect(await failing.manager.addWorkspace("/tmp/x")).toEqual({ ok: false, error: "工作区写入失败" });
    const ctx = setup();
    const added = await ctx.manager.addWorkspace("/tmp/y");
    if (added.workspace === undefined) throw new Error("workspace 未创建");
    ctx.tables.workspaces.delete = async () => {
      throw new Error("x");
    };
    expect(await ctx.manager.removeWorkspace(added.workspace.id)).toEqual({ ok: false, error: "工作区删除失败" });
  });
});

describe("agents manager conversations", () => {
  it("validates createConversation input and stores optional config", async () => {
    const ctx = setup();
    const added = await ctx.manager.addWorkspace("/tmp/work");
    if (added.workspace === undefined) throw new Error("workspace 未创建");
    const ws = added.workspace.id;
    expect(await ctx.manager.createConversation({ workspaceId: "nope", agentId: "claude-code" })).toEqual({
      ok: false,
      error: "工作区不存在",
      notFound: true,
    });
    expect(await ctx.manager.createConversation({ workspaceId: ws, agentId: "unknown" })).toEqual({ ok: false, error: "Agent 不存在" });
    expect(await ctx.manager.createConversation({ workspaceId: ws, agentId: "codex" })).toEqual({
      ok: false,
      error: "Agent Codex 在本机不可用",
    });
    expect(await ctx.manager.createConversation({ workspaceId: ws, agentId: "claude-code", permissionMode: "bogus" })).toEqual({
      ok: false,
      error: "无效的权限模式",
    });
    expect(await ctx.manager.createConversation({ workspaceId: ws, agentId: "claude-code", model: "x".repeat(121) })).toEqual({
      ok: false,
      error: "模型名过长",
    });
    expect(await ctx.manager.createConversation({ workspaceId: ws, agentId: "claude-code", effort: "minimal" })).toEqual({
      ok: false,
      error: "无效的思考深度",
    });
    const created = await ctx.manager.createConversation({
      workspaceId: ws,
      agentId: "claude-code",
      model: "  m1  ",
      permissionMode: "plan",
      effort: "high",
    });
    expect(created).toMatchObject({
      ok: true,
      conversation: {
        id: "id-1",
        workspaceId: ws,
        agentId: "claude-code",
        kind: "claude-code",
        title: "",
        status: "idle",
        model: "m1",
        permissionMode: "plan",
        effort: "high",
      },
    });
  });

  it("lists conversations filtered by workspace and sorted by updatedAt", async () => {
    const ctx = setup();
    const { workspace, conversation } = await workspaceAndConversation(ctx);
    const other = await ctx.manager.addWorkspace("/tmp/other");
    if (other.workspace === undefined) throw new Error("workspace 未创建");
    const second = await ctx.manager.createConversation({ workspaceId: other.workspace.id, agentId: "claude-code" });
    expect(ctx.manager.listConversations(workspace.id).map((c) => c.id)).toEqual([conversation.id]);
    expect(ctx.manager.listConversations().map((c) => c.id)).toEqual([second.conversation?.id, conversation.id]);
    await ctx.manager.renameConversation(conversation.id, "fresh");
    expect(ctx.manager.listConversations().map((c) => c.id)).toEqual([conversation.id, second.conversation?.id]);
  });

  it("returns an error when the running state cannot be saved", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    ctx.tables.conversations.put = async () => {
      throw new Error("x");
    };
    expect(await ctx.manager.prompt(conversation.id, { text: "hi" })).toEqual({ ok: false, error: "对话状态写入失败" });
    expect(ctx.calls).toHaveLength(0);
  });
});

describe("agents manager prompt lifecycle", () => {
  it("launches the driver, persists events and broadcasts deltas, meta and status", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    const payloads: BroadcastPayload[] = [];
    ctx.manager.subscribe(conversation.id, (payload) => payloads.push(payload));
    expect(await ctx.manager.prompt(conversation.id, { text: "  hello  " })).toEqual({ ok: true });
    expect(ctx.calls).toHaveLength(1);
    const claudeEntry = AGENTS["claude-code"]?.entry;
    if (claudeEntry === undefined) throw new Error("fixture 缺 claude-code");
    expect(ctx.calls[0]).toMatchObject({ cwd: "/tmp/work", conversation: { id: conversation.id }, entry: claudeEntry });
    expect(ctx.calls[0]?.driver.protocol.prompts).toEqual(["hello"]);
    expect(ctx.store.getConversation(conversation.id)).toMatchObject({ status: "running", title: "hello" });
    const hooks = ctx.calls[0]?.hooks;
    if (hooks === undefined) throw new Error("driver 未拉起");
    hooks.delta("c1", "text", "Hel");
    hooks.emit({ type: "item-start", itemId: "c1", kind: "assistant" });
    hooks.meta({ sessionRef: "sess-9", model: "claude-x" });
    hooks.emit({ type: "item-final", itemId: "c1", patch: { text: "Hello" } });
    hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    expect(ctx.store.getConversation(conversation.id)).toMatchObject({
      status: "idle",
      agentSessionRef: "sess-9",
      resolvedModel: "claude-x",
    });
    expect(ctx.store.listEvents(conversation.id).map((r) => [r.seq, r.event.type])).toEqual([
      [1, "user-message"],
      [2, "turn-start"],
      [3, "item-start"],
      [4, "item-final"],
      [5, "turn-end"],
    ]);
    expect(payloads).toContainEqual({ kind: "delta", itemId: "c1", field: "text", delta: "Hel" });
    expect(payloads.some((p) => p.kind === "status" && p.conversation.status === "idle")).toBe(true);
    expect(payloads.some((p) => p.kind === "event" && p.event.type === "item-final")).toBe(true);
    await ctx.manager.prompt(conversation.id, { text: "next" });
    expect(ctx.calls).toHaveLength(1);
    expect(ctx.calls[0]?.driver.protocol.prompts).toEqual(["hello", "next"]);
    ctx.calls[0]?.onExit({ code: 1, signal: null, stderrTail: "fatal detail" });
    await settle();
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("error");
    const [errorItem, turnEnd] = eventsOf(ctx, conversation.id).slice(-2);
    expect(errorItem).toMatchObject({ type: "item-start", kind: "error", status: "failed" });
    expect(errorItem?.text).toContain("Agent 进程退出（code=1）");
    expect(errorItem?.text).toContain("fatal detail");
    expect(turnEnd).toMatchObject({ type: "turn-end", status: "error", error: "Agent 进程退出（code=1）" });
    await ctx.manager.prompt(conversation.id, { text: "after" });
    expect(ctx.calls).toHaveLength(2);
    expect(ctx.calls[1]?.conversation.agentSessionRef).toBe("sess-9");
    ctx.manager.dispose();
  });

  it("validates prompts and queues messages while running", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    expect(await ctx.manager.prompt(conversation.id, { text: "   " })).toEqual({ ok: false, error: "消息不能为空" });
    expect(await ctx.manager.prompt(conversation.id, { text: "x".repeat(20001) })).toEqual({ ok: false, error: "消息过长" });
    expect(await ctx.manager.prompt("missing", { text: "hi" })).toEqual({ ok: false, error: "对话不存在", notFound: true });
    const first = ctx.manager.prompt(conversation.id, { text: "one" });
    expect(await ctx.manager.prompt(conversation.id, { text: "two" })).toEqual({ ok: true, queued: true });
    expect(await first).toEqual({ ok: true });
    expect(await ctx.manager.prompt(conversation.id, { text: "three" })).toEqual({ ok: true, queued: true });
    expect(ctx.store.getConversation(conversation.id)?.queued?.map((item) => item.text)).toEqual(["two", "three"]);
    expect(ctx.calls[0]?.driver.protocol.prompts).toEqual(["one"]);
  });

  it("附件：id 解析成暂存文件进驱动，事件只落元数据；缺失或超量直接拒绝且不翻 running", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    const pngBytes = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    const png = await ctx.attachments.save(conversation.id, { name: "shot.png", mimeType: "image/png", data: pngBytes.toString("base64") });
    const note = await ctx.attachments.save(conversation.id, { name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") });
    expect(await ctx.manager.prompt(conversation.id, { text: "看看", attachmentIds: [png.id, note.id] })).toEqual({ ok: true });
    const input = ctx.calls[0]?.driver.protocol.inputs[0];
    expect(input?.text).toBe("看看");
    expect(input?.attachments?.map(({ id, kind }) => ({ id, kind }))).toEqual([
      { id: png.id, kind: "image" },
      { id: note.id, kind: "file" },
    ]);
    expect(input?.attachments?.[0]?.data).toBe(pngBytes.toString("base64"));
    expect(input?.attachments?.[1]?.data).toBeUndefined();
    expect(eventsOf(ctx, conversation.id)[0]).toEqual({
      type: "user-message",
      text: "看看",
      attachments: [
        { id: png.id, name: "shot.png", kind: "image", mimeType: "image/png", size: pngBytes.length },
        { id: note.id, name: "notes.txt", kind: "file", mimeType: "application/octet-stream", size: 2 },
      ],
    });
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();

    expect(await ctx.manager.prompt(conversation.id, { text: "", attachmentIds: [png.id] })).toEqual({ ok: true });
    expect(ctx.calls[0]?.driver.protocol.inputs[1]?.text).toBe("");
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();

    expect(await ctx.manager.prompt(conversation.id, { text: "hi", attachmentIds: ["missing"] })).toEqual({ ok: false, error: "附件不存在或已移除" });
    expect(ctx.store.getConversation(conversation.id)?.status).toBe("idle");
    expect(await ctx.manager.prompt(conversation.id, { text: "hi", attachmentIds: Array.from({ length: 11 }, (_, i) => `a${i}`) })).toEqual({
      ok: false,
      error: "每条消息最多 10 个附件",
    });
    expect(eventsOf(ctx, conversation.id).filter((event) => event.type === "user-message")).toHaveLength(2);
    expect(ctx.calls).toHaveLength(1);
  });

  it("codex 对话带附件直接拒绝，纯文本照常", async () => {
    const codex = AGENTS.codex;
    if (codex === undefined) throw new Error("fixture 缺少 codex");
    const ctx = setup({ codex: { ...codex, item: { ...codex.item, available: true } } });
    const added = await ctx.manager.addWorkspace("/tmp/work");
    if (added.workspace === undefined) throw new Error("workspace 未创建");
    const created = await ctx.manager.createConversation({ workspaceId: added.workspace.id, agentId: "codex" });
    if (created.conversation === undefined) throw new Error("conversation 未创建");
    expect(await ctx.manager.prompt(created.conversation.id, { text: "hi", attachmentIds: ["whatever"] })).toEqual({ ok: false, error: "Codex 暂不支持附件" });
    expect(ctx.calls).toHaveLength(0);
    expect(await ctx.manager.prompt(created.conversation.id, { text: "hi" })).toEqual({ ok: true });
    expect(ctx.calls[0]?.driver.protocol.prompts).toEqual(["hi"]);
  });

  it("describes startup failures and signals in error items", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "one" });
    ctx.calls[0]?.onExit({ code: null, signal: null, error: new Error("ENOENT") });
    await settle();
    expect(eventsOf(ctx, conversation.id).at(-2)?.text).toContain("进程启动失败：ENOENT");
    await ctx.manager.prompt(conversation.id, { text: "two" });
    ctx.calls[1]?.onExit({ code: null, signal: "SIGKILL" });
    await settle();
    expect(eventsOf(ctx, conversation.id).at(-1)).toMatchObject({
      type: "turn-end",
      status: "error",
      error: "Agent 进程终止（signal=SIGKILL）",
    });
  });
});

describe("agents manager pin and workspace update", () => {
  it("pins and unpins a conversation without touching updatedAt or the runtime", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "hi" });
    const beforePin = ctx.store.getConversation(conversation.id)?.updatedAt;
    const pinned = await ctx.manager.pinConversation(conversation.id, true);
    expect(pinned).toMatchObject({ ok: true, conversation: { pinned: true } });
    expect(pinned.conversation?.updatedAt).toBe(beforePin);
    expect(ctx.store.getConversation(conversation.id)?.pinned).toBe(true);
    expect(ctx.calls[0]?.driver.disposed).toBe(false);
    const unpinned = await ctx.manager.pinConversation(conversation.id, false);
    expect(unpinned.conversation?.pinned).toBeUndefined();
    expect(ctx.store.getConversation(conversation.id)).not.toHaveProperty("pinned");
    expect(await ctx.manager.pinConversation("nope", true)).toEqual({ ok: false, error: "对话不存在", notFound: true });
  });

  it("fails pin when the store write fails", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    ctx.tables.conversations.put = async () => {
      throw new Error("x");
    };
    expect(await ctx.manager.pinConversation(conversation.id, true)).toEqual({ ok: false, error: "对话写入失败" });
  });

  it("updates workspace name, pin and group with validation", async () => {
    const ctx = setup();
    const added = await ctx.manager.addWorkspace("/tmp/work");
    if (added.workspace === undefined) throw new Error("workspace 未创建");
    const id = added.workspace.id;
    const renamed = await ctx.manager.updateWorkspace(id, { name: "  我的工作区  " });
    expect(renamed.workspace?.name).toBe("我的工作区");
    expect(await ctx.manager.updateWorkspace(id, { name: "  " })).toEqual({ ok: false, error: "工作区名称须为 1-200 字符" });
    expect(await ctx.manager.updateWorkspace(id, { name: "x".repeat(201) })).toEqual({ ok: false, error: "工作区名称须为 1-200 字符" });
    const pinned = await ctx.manager.updateWorkspace(id, { pinned: true });
    expect(pinned.workspace?.pinned).toBe(true);
    expect((await ctx.manager.updateWorkspace(id, { pinned: false })).workspace).not.toHaveProperty("pinned");
    const grouped = await ctx.manager.updateWorkspace(id, { group: " fleet " });
    expect(grouped.workspace?.group).toBe("fleet");
    expect((await ctx.manager.updateWorkspace(id, { group: "" })).workspace).not.toHaveProperty("group");
    expect(await ctx.manager.updateWorkspace(id, { group: "x".repeat(25) })).toEqual({ ok: false, error: "分组名须为 1-24 字符" });
    const avatar = await ctx.manager.updateWorkspace(id, { avatarIcon: " rocket ", avatarColor: "#3B82F6" });
    expect(avatar.workspace?.avatarIcon).toBe("rocket");
    expect(avatar.workspace?.avatarColor).toBe("#3b82f6");
    const clearedAvatar = await ctx.manager.updateWorkspace(id, { avatarIcon: "", avatarColor: "" });
    expect(clearedAvatar.workspace).not.toHaveProperty("avatarIcon");
    expect(clearedAvatar.workspace).not.toHaveProperty("avatarColor");
    expect(await ctx.manager.updateWorkspace(id, { avatarIcon: "Bad Icon" })).toEqual({ ok: false, error: "头像图标不合法" });
    expect(await ctx.manager.updateWorkspace(id, { avatarColor: "blue" })).toEqual({ ok: false, error: "头像颜色须为 #rrggbb" });
    expect(await ctx.manager.updateWorkspace("nope", { pinned: true })).toEqual({ ok: false, error: "工作区不存在", notFound: true });
  });

  it("fails workspace update when the store write fails", async () => {
    const ctx = setup();
    const added = await ctx.manager.addWorkspace("/tmp/work");
    if (added.workspace === undefined) throw new Error("workspace 未创建");
    ctx.tables.workspaces.put = async () => {
      throw new Error("x");
    };
    expect(await ctx.manager.updateWorkspace(added.workspace.id, { pinned: true })).toEqual({ ok: false, error: "工作区写入失败" });
  });

  it("orders workspaces pinned first, then groups by first occurrence, then others", async () => {
    const ctx = setup();
    const add = async (path: string): Promise<string> => {
      const added = await ctx.manager.addWorkspace(path);
      if (added.workspace === undefined) throw new Error("workspace 未创建");
      return added.workspace.id;
    };
    const a = await add("/tmp/a");
    const b = await add("/tmp/b");
    const c = await add("/tmp/c");
    const d = await add("/tmp/d");
    const e = await add("/tmp/e");
    await ctx.manager.updateWorkspace(c, { group: "g2" });
    await ctx.manager.updateWorkspace(a, { group: "g1" });
    await ctx.manager.updateWorkspace(d, { pinned: true });
    await ctx.manager.updateWorkspace(b, { group: "g2" });
    expect(ctx.manager.listWorkspaces().map((w) => w.id)).toEqual([d, a, b, c, e]);
  });
});
