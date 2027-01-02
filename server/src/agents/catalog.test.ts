import { describe, expect, it } from "vitest";
import { buildCatalog, installSource, isAvailable } from "./catalog.js";
import type { Probe } from "./fs-list.js";
import { normalizeAgents } from "./config.js";

function probe({ commands = ["claude"] }: { commands?: string[] } = {}): Probe {
  const commandSet = new Set(commands);
  return { commandExists: (command) => commandSet.has(command) };
}

describe("isAvailable", () => {
  it("requires the command to resolve", () => {
    expect(isAvailable({ id: "a", kind: "claude-code", label: "A", command: "claude", args: [], preset: false }, probe())).toBe(true);
    expect(isAvailable({ id: "a", kind: "claude-code", label: "A", command: "codex", args: [], preset: false }, probe())).toBe(false);
    expect(isAvailable({ id: "a", kind: "claude-code", label: "A", command: "", args: [], preset: false }, probe())).toBe(false);
    expect(isAvailable({ id: "a", kind: "workbuddy", label: "A", command: "node", args: [], preset: false }, probe({ commands: ["node"] }))).toBe(true);
  });
});

describe("installSource", () => {
  it("infers Homebrew / npm from path prefixes and stays silent otherwise", () => {
    expect(installSource("/opt/homebrew/bin/claude", "/data")).toBe("Homebrew");
    expect(installSource("/usr/local/bin/claude", "/data")).toBe("Homebrew");
    expect(installSource("/data/install/claude-code/node_modules/.bin/claude", "/data")).toBe("npm");
    expect(installSource("/Users/x/.nvm/versions/node/v1/bin/codex", "/data")).toBe("npm");
    expect(installSource("/Users/x/bin/claude", "/data")).toBeUndefined();
  });
});

describe("buildCatalog", () => {
  it("decides installability by kind: a custom claude-code entry is installable, an ACP entry is not", () => {
    const items = buildCatalog(
      [
        { id: "my-claude", kind: "claude-code", label: "My Claude", command: "claude", args: [], preset: false },
        { id: "acp-gemini", kind: "acp", label: "Gemini", command: "gemini", args: [], preset: false },
      ],
      probe(),
    );
    expect(items.map((item) => [item.id, item.installable])).toEqual([
      ["my-claude", true],
      ["acp-gemini", false],
    ]);
  });

  it("lists builtin entries with availability and hides unavailable presets", () => {
    const items = buildCatalog(normalizeAgents(undefined), probe());
    expect(items.map((item) => item.id)).toEqual(["claude-code", "codex"]);
    expect(items[0]).toEqual({
      attachments: true,
      id: "claude-code",
      kind: "claude-code",
      label: "Claude Code",
      available: true,
      installable: true,
      permissionModes: ["default", "acceptEdits", "plan", "bypassPermissions"],
      efforts: ["low", "medium", "high", "xhigh", "max"],
      models: ["opus", "sonnet", "haiku"],
    });
    expect(items[1]?.available).toBe(false);
    expect(items[1]?.installable).toBe(true);
    expect(items[1]?.models).toBeUndefined();
    expect(items[1]?.efforts).toEqual(["minimal", "low", "medium", "high", "xhigh"]);
  });

  it("marks presets and custom entries as not installable", () => {
    const items = buildCatalog(normalizeAgents([{ id: "my-acp", kind: "acp", command: "my-acp" }]), probe({ commands: ["claude", "gemini", "my-acp"] }));
    expect(items.map((item) => [item.id, item.installable])).toEqual([
      ["claude-code", true],
      ["codex", true],
      ["acp-gemini", false],
      ["my-acp", false],
    ]);
  });

  it("passes config models through to catalog items", () => {
    const items = buildCatalog(
      normalizeAgents([{ id: "claude-code", models: ["opus"] }, { id: "my-acp", kind: "acp", command: "my-acp", models: ["m1"] }]),
      probe({ commands: ["claude", "my-acp"] }),
    );
    expect(items.find((item) => item.id === "claude-code")?.models).toEqual(["opus"]);
    expect(items.find((item) => item.id === "my-acp")?.models).toEqual(["m1"]);
  });

  it("shows presets once their command exists and includes custom entries", () => {
    const items = buildCatalog(normalizeAgents([{ id: "my-acp", kind: "acp", label: "My ACP", command: "my-acp", args: [] }]), probe({ commands: ["gemini", "my-acp"] }));
    expect(items.map((item) => item.id)).toEqual(["claude-code", "codex", "acp-gemini", "my-acp"]);
    const gemini = items.find((item) => item.id === "acp-gemini");
    expect(gemini?.available).toBe(true);
    expect(gemini?.permissionModes).toEqual([]);
    expect(gemini?.efforts).toEqual([]);
    expect(items.find((item) => item.id === "acp-opencode")).toBeUndefined();
  });

  it("passes default model and permission mode through to catalog items", () => {
    const items = buildCatalog(
      normalizeAgents(undefined, [
        {
          id: "claude-code",
          kind: "claude-code",
          label: "Claude Code",
          command: "claude",
          args: [],
          preset: false,
          defaultModel: "sonnet",
          defaultPermissionMode: "plan",
          defaultEffort: "high",
        },
      ]),
      probe(),
    );
    expect(items[0]).toMatchObject({ defaultModel: "sonnet", defaultPermissionMode: "plan", defaultEffort: "high" });
    expect(items[1]?.defaultModel).toBeUndefined();
    expect(items[1]?.defaultEffort).toBeUndefined();
  });
});
