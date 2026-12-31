import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it } from "vitest";
import { startDriver } from "./driver.js";
import type { DriverStartInput } from "./driver.js";
import type { AgentEntry, AgentKind, ConversationRecord, Driver, DriverExitInfo, MetaPatch, TranscriptEvent } from "./types.js";

const FIXTURE = fileURLToPath(new URL("./driver-fixture.mjs", import.meta.url));
const TIMEOUT_MS = 8000;
const roots: string[] = [];

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

interface Rig {
  driver: Driver;
  events: TranscriptEvent[];
  metas: MetaPatch[];
  exits: DriverExitInfo[];
  until(predicate: () => boolean): Promise<void>;
}

function until(predicate: () => boolean, timeoutMs = TIMEOUT_MS): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  return new Promise((resolve, reject) => {
    const tick = (): void => {
      if (predicate()) return resolve();
      if (Date.now() > deadline) return reject(new Error("条件未在限时内满足"));
      setTimeout(tick, 10);
    };
    tick();
  });
}

function start(kind: AgentKind, args: string[], model?: string): Rig {
  const cwd = mkdtempSync(join(tmpdir(), "fleet-driver-"));
  roots.push(cwd);
  const entry: AgentEntry = { id: "fx", kind, label: "Fixture", command: process.execPath, args: [FIXTURE, ...args], preset: false };
  const conversation: ConversationRecord = {
    id: "conv-1",
    workspaceId: "ws-1",
    agentId: "fx",
    kind,
    title: "",
    createdAt: "2026-12-31T00:00:00.000Z",
    updatedAt: "2026-12-31T00:00:00.000Z",
    status: "running",
  };
  if (model !== undefined) conversation.model = model;
  const events: TranscriptEvent[] = [];
  const metas: MetaPatch[] = [];
  const exits: DriverExitInfo[] = [];
  const input: DriverStartInput = {
    entry,
    conversation,
    cwd,
    hooks: {
      emit: (event) => events.push(event),
      delta: () => {},
      meta: (patch) => metas.push(patch),
    },
    onExit: (info) => exits.push(info),
  };
  const driver = startDriver(input);
  return { driver, events, metas, exits, until: (predicate) => until(predicate) };
}

describe("driver（真实子进程 + 真实 stdio）", () => {
  it("claude-stream：跨 chunk 的半行与一次多行都按行交付，坏行跳过，回复/统计/stderr 收齐", async () => {
    const rig = start("claude-code", []);
    rig.driver.protocol.prompt({ text: "ping" });
    await rig.until(() => rig.events.some((event) => event.type === "turn-end"));
    expect(rig.events.map((event) => event.type)).toEqual(["item-start", "item-final", "turn-end"]);
    expect(rig.events[1]).toEqual({ type: "item-final", itemId: "m1b0", patch: { text: "pong" } });
    expect(rig.events[2]).toEqual({
      type: "turn-end",
      status: "ok",
      usage: { durationMs: 1200, inputTokens: 10, outputTokens: 5, costUsd: 0.5 },
    });
    expect(rig.metas).toContainEqual({ sessionRef: "fx-session-1" });
    expect(rig.metas).toContainEqual({ model: "fx-model" });
    expect(rig.exits).toHaveLength(0);

    rig.driver.dispose();
    await rig.until(() => rig.exits.length === 1);
    expect(rig.exits[0]).toMatchObject({ code: 0, signal: null });
    expect(rig.exits[0]?.stderrTail).toContain("fixture stderr warning");
  });

  it("claude-stream：进程退出时 flush 没有换行的尾行，turn-end 不丢", async () => {
    const rig = start("claude-code", ["tail"]);
    rig.driver.protocol.prompt({ text: "ping" });
    await rig.until(() => rig.exits.length === 1);
    expect(rig.events).toContainEqual({ type: "turn-end", status: "ok" });
    expect(rig.exits[0]).toMatchObject({ code: 0, signal: null });
  });

  it("dispose 先 SIGTERM，忽略信号时宽限期后 SIGKILL 并回调 onExit", async () => {
    const rig = start("claude-code", ["stubborn"]);
    await new Promise((resolve) => setTimeout(resolve, 150));
    const startedAt = Date.now();
    rig.driver.dispose();
    await new Promise((resolve) => setTimeout(resolve, 500));
    expect(rig.exits).toHaveLength(0);
    await rig.until(() => rig.exits.length === 1);
    expect(rig.exits[0]).toMatchObject({ code: null, signal: "SIGKILL" });
    expect(Date.now() - startedAt).toBeGreaterThanOrEqual(1900);
  });

  it("acp：握手前排队 prompt 就绪后补发，JSON-RPC 回复收成回合事件", async () => {
    const rig = start("acp", ["acp"]);
    rig.driver.protocol.prompt({ text: "ping" });
    await rig.until(() => rig.events.some((event) => event.type === "turn-end"));
    const texts = rig.events.flatMap((event) => (event.type === "item-final" && typeof event.patch.text === "string" ? [event.patch.text] : []));
    expect(texts).toEqual(["pong"]);
    expect(rig.events.at(-1)).toEqual({ type: "turn-end", status: "ok" });
    expect(rig.metas).toContainEqual({ sessionRef: "acp-fx-1" });
    rig.driver.dispose();
    await rig.until(() => rig.exits.length === 1);
    expect(rig.exits[0]).toMatchObject({ code: 0, signal: null });
  });

  it("启动不存在的命令时回调 onExit 带 error 而不是抛出", async () => {
    const cwd = mkdtempSync(join(tmpdir(), "fleet-driver-"));
    roots.push(cwd);
    const exits: DriverExitInfo[] = [];
    const entry: AgentEntry = { id: "fx", kind: "claude-code", label: "Fixture", command: join(cwd, "no-such-binary"), args: [], preset: false };
    const conversation: ConversationRecord = {
      id: "conv-1",
      workspaceId: "ws-1",
      agentId: "fx",
      kind: "claude-code",
      title: "",
      createdAt: "2026-12-31T00:00:00.000Z",
      updatedAt: "2026-12-31T00:00:00.000Z",
      status: "running",
    };
    startDriver({
      entry,
      conversation,
      cwd,
      hooks: { emit: () => {}, delta: () => {}, meta: () => {} },
      onExit: (info) => exits.push(info),
    });
    await until(() => exits.length === 1);
    expect(exits[0]?.error).toBeInstanceOf(Error);
    expect(exits[0]?.code).toBeNull();
  });
});
