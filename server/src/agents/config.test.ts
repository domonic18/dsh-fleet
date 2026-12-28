import { describe, expect, it } from "vitest";
import { AGENT_KINDS, PERMISSION_MODES, builtinAgentIds, findAgent, normalizeAgents } from "./config.js";
import type { AgentEntry } from "./types.js";

describe("normalizeAgents", () => {
  it("returns builtin entries without machine-specific paths", () => {
    const entries = normalizeAgents(undefined);
    const ids = entries.map((entry) => entry.id);
    expect(ids).toEqual(["claude-code", "codex", "acp-gemini", "acp-opencode"]);
    expect(entries.find((entry) => entry.id === "workbuddy")).toBeUndefined();
    expect(entries.find((entry) => entry.id === "acp-gemini")?.preset).toBe(true);
    expect(entries.find((entry) => entry.id === "claude-code")?.models).toEqual(["default", "opus", "sonnet", "haiku"]);
    expect(entries.find((entry) => entry.id === "codex")?.models).toBeUndefined();
  });

  it("overrides builtin and custom models via config", () => {
    const entries = normalizeAgents([
      { id: "claude-code", models: ["opus", "sonnet"] },
      { id: "my-acp", kind: "acp", command: "my-acp", models: ["m1", 2, "m2"] },
    ]);
    expect(entries.find((entry) => entry.id === "claude-code")?.models).toEqual(["opus", "sonnet"]);
    expect(entries.find((entry) => entry.id === "my-acp")?.models).toEqual(["m1", "m2"]);
  });

  it("overrides a builtin entry by id and clears preset and files", () => {
    const entries = normalizeAgents([
      { id: "claude-code", label: "CC 自定义", command: "/opt/claude", args: ["--x"] },
      { id: "acp-gemini", command: "/opt/gemini", args: ["--experimental-acp"] },
    ]);
    const claude = entries.find((entry) => entry.id === "claude-code");
    expect(claude).toMatchObject({ label: "CC 自定义", command: "/opt/claude", args: ["--x"], files: [], preset: false });
    const gemini = entries.find((entry) => entry.id === "acp-gemini");
    expect(gemini?.preset).toBe(false);
  });

  it("injects workbuddy purely from config with the node command default", () => {
    const entries = normalizeAgents([{ id: "workbuddy", kind: "workbuddy", args: ["/custom/cli.mjs"] }]);
    const workbuddy = entries.find((entry) => entry.id === "workbuddy");
    expect(workbuddy).toMatchObject({ kind: "workbuddy", command: "node", args: ["/custom/cli.mjs"], files: [], preset: false });
  });

  it("appends custom entries and skips invalid ones", () => {
    const entries = normalizeAgents([
      { id: "my-acp", kind: "acp", label: "My ACP", command: "my-acp", args: ["serve"] },
      { id: "no-command", kind: "acp" },
      { id: "bad-kind", kind: "unknown", command: "x" },
      { id: "", kind: "acp", command: "x" },
      { kind: "acp", command: "x" },
      { id: "my-codex", kind: "codex" },
      { id: "my-cc", kind: "claude-code" },
      { id: "my-wb", kind: "workbuddy" },
    ]);
    const custom = entries.slice(4);
    expect(custom.map((entry) => entry.id)).toEqual(["my-acp", "my-codex", "my-cc", "my-wb"]);
    expect(custom[0]).toMatchObject({ kind: "acp", label: "My ACP", command: "my-acp", args: ["serve"], files: [], preset: false });
    expect(custom[1]?.command).toBe("codex");
    expect(custom[2]?.command).toBe("claude");
    expect(custom[3]).toMatchObject({ command: "node", args: [], files: [] });
  });

  it("exposes kinds and permission modes for every kind", () => {
    for (const kind of AGENT_KINDS) expect(PERMISSION_MODES[kind]).toBeInstanceOf(Array);
  });
});

describe("normalizeAgents with user entries", () => {
  const userEntry = (overrides: Partial<AgentEntry>): AgentEntry => ({
    id: "my-agent",
    kind: "claude-code",
    label: "我的 Agent",
    command: "claude",
    args: [],
    files: [],
    preset: true,
    ...overrides,
  });

  it("overrides builtin and env entries in place and appends new ones with preset cleared", () => {
    const entries = normalizeAgents(
      [{ id: "claude-code", label: "来自 env" }],
      [userEntry({ id: "claude-code", label: "来自用户", defaultModel: "sonnet" }), userEntry({})],
    );
    const claude = entries.find((entry) => entry.id === "claude-code");
    expect(claude).toMatchObject({ label: "来自用户", defaultModel: "sonnet", preset: false, files: [] });
    expect(entries.map((entry) => entry.id)).toEqual(["claude-code", "codex", "acp-gemini", "acp-opencode", "my-agent"]);
    const custom = entries.find((entry) => entry.id === "my-agent");
    expect(custom).toMatchObject({ label: "我的 Agent", preset: false });
    expect(custom?.defaultModel).toBeUndefined();
  });

  it("does not mutate the user entries and exposes builtin ids", () => {
    const user = userEntry({});
    const entries = normalizeAgents(undefined, [user]);
    entries[entries.length - 1]!.label = "改名";
    expect(user.label).toBe("我的 Agent");
    expect(user.preset).toBe(true);
    expect(builtinAgentIds()).toEqual(["claude-code", "codex", "acp-gemini", "acp-opencode"]);
  });
});

describe("findAgent", () => {
  it("finds an entry from normalized config", () => {
    expect(findAgent(undefined, "claude-code")?.kind).toBe("claude-code");
    expect(findAgent([{ id: "custom", kind: "acp", command: "custom-acp" }], "custom")?.command).toBe("custom-acp");
    expect(findAgent(undefined, "missing")).toBeUndefined();
    expect(findAgent(undefined, "")).toBeUndefined();
  });

  it("finds user entries", () => {
    const user: AgentEntry = { id: "mine", kind: "codex", label: "Mine", command: "codex", args: [], files: [], preset: false };
    expect(findAgent(undefined, "mine", [user])?.label).toBe("Mine");
  });
});
