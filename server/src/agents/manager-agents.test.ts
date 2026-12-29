import { afterEach, describe, expect, it } from "vitest";
import { AGENTS, eventsOf, setup, settle, workspaceAndConversation } from "./manager-fixture.js";
import type { SetupCtx } from "./manager-fixture.js";
import type { AgentEntry } from "./types.js";

const original = AGENTS["claude-code"]!.entry;

function withEntry(overrides: Partial<AgentEntry>): void {
  AGENTS["claude-code"]!.entry = { ...original, ...overrides };
}

async function endTurn(ctx: SetupCtx, conversationId: string, callIndex: number): Promise<void> {
  ctx.calls[callIndex]?.hooks.emit({ type: "turn-end", status: "ok" });
  await settle();
  expect(ctx.store.getConversation(conversationId)?.status).toBe("idle");
}

afterEach(() => {
  AGENTS["claude-code"]!.entry = original;
});

describe("agents manager agent defaults and runtime rebuild", () => {
  it("passes agent defaults to the driver at prompt time without writing them back", async () => {
    const ctx = setup();
    withEntry({ defaultModel: "opus", defaultPermissionMode: "plan", defaultEffort: "high" });
    const plain = await workspaceAndConversation(ctx);
    const pinned = await workspaceAndConversation(ctx, { model: "haiku", permissionMode: "default", effort: "low" });
    await ctx.manager.prompt(plain.conversation.id, { text: "hi" });
    await ctx.manager.prompt(pinned.conversation.id, { text: "hi" });
    expect(ctx.calls[0]?.conversation).toMatchObject({ model: "opus", permissionMode: "plan", effort: "high" });
    expect(ctx.calls[1]?.conversation).toMatchObject({ model: "haiku", permissionMode: "default", effort: "low" });
    expect(ctx.store.getConversation(plain.conversation.id)).not.toHaveProperty("model");
    expect(ctx.store.getConversation(plain.conversation.id)).not.toHaveProperty("permissionMode");
    expect(ctx.store.getConversation(plain.conversation.id)).not.toHaveProperty("effort");
  });

  it("reuses the idle runtime until the entry fingerprint changes", async () => {
    const ctx = setup();
    const { conversation } = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(conversation.id, { text: "one" });
    await endTurn(ctx, conversation.id, 0);
    await ctx.manager.prompt(conversation.id, { text: "two" });
    expect(ctx.calls).toHaveLength(1);
    expect(ctx.calls[0]?.driver.protocol.prompts).toEqual(["one", "two"]);
    ctx.calls[0]?.hooks.emit({ type: "turn-end", status: "ok" });
    await settle();
    withEntry({ args: ["--debug"] });
    await ctx.manager.prompt(conversation.id, { text: "three" });
    expect(ctx.calls).toHaveLength(2);
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    expect(ctx.calls[1]?.entry.args).toEqual(["--debug"]);
    expect(ctx.calls[1]?.driver.protocol.prompts).toEqual(["three"]);
    await endTurn(ctx, conversation.id, 1);
    withEntry({ defaultEffort: "high" });
    await ctx.manager.prompt(conversation.id, { text: "four" });
    expect(ctx.calls).toHaveLength(3);
    expect(ctx.calls[2]?.conversation.effort).toBe("high");
  });

  it("kills only idle runtimes of the agent and leaves other agents alone", async () => {
    const ctx = setup();
    const first = await workspaceAndConversation(ctx);
    const second = await workspaceAndConversation(ctx);
    await ctx.manager.prompt(first.conversation.id, { text: "one" });
    await ctx.manager.prompt(second.conversation.id, { text: "two" });
    await endTurn(ctx, first.conversation.id, 0);
    expect(ctx.manager.killAgentRuntimes("codex")).toBe(0);
    expect(ctx.manager.killAgentRuntimes("claude-code")).toBe(1);
    expect(ctx.calls[0]?.driver.disposed).toBe(true);
    expect(ctx.calls[1]?.driver.disposed).toBe(false);
    expect(eventsOf(ctx, second.conversation.id).at(-1)?.type).toBe("turn-start");
    ctx.manager.dispose();
  });
});
