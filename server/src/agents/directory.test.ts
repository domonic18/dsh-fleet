import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { createAgentDirectory, parseAgentSave } from "./directory.js";
import type { AgentEntry } from "./types.js";

const roots: string[] = [];
const warnings: string[] = [];

const valid = {
  id: "my-claude",
  kind: "claude-code",
  label: "我的 Claude",
  command: "/opt/claude",
  args: ["--debug"],
  models: ["opus", "sonnet"],
  defaultModel: "sonnet",
  defaultPermissionMode: "plan",
};

function tmpDir(): string {
  const root = mkdtempSync(join(tmpdir(), "fleet-directory-"));
  roots.push(root);
  return root;
}

function directory(dataDir: string) {
  return createAgentDirectory({ dataDir, warn: (message) => warnings.push(message) });
}

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
  warnings.splice(0);
});

describe("parseAgentSave", () => {
  it("normalizes a new entry with defaults and trims label/command", () => {
    const parsed = parseAgentSave({ ...valid, label: "  我的 Claude  ", command: " /opt/claude " });
    expect(parsed).toEqual({
      entry: {
        id: "my-claude",
        kind: "claude-code",
        label: "我的 Claude",
        command: "/opt/claude",
        args: ["--debug"],
            preset: false,
        models: ["opus", "sonnet"],
        defaultModel: "sonnet",
        defaultPermissionMode: "plan",
      },
    });
  });

  it("omits empty optionals so that clearing means falling back", () => {
    const parsed = parseAgentSave({ id: "x", kind: "codex", label: "X", command: "codex", defaultModel: "", defaultPermissionMode: "  " });
    expect(parsed).toEqual({ entry: { id: "x", kind: "codex", label: "X", command: "codex", args: [], preset: false } });
  });

  it("validates defaultEffort against the kind", () => {
    const parsed = parseAgentSave({ id: "x", kind: "claude-code", label: "X", command: "claude", defaultEffort: "high" });
    expect(parsed).toEqual({
      entry: { id: "x", kind: "claude-code", label: "X", command: "claude", args: [], preset: false, defaultEffort: "high" },
    });
    expect(parseAgentSave({ id: "x", kind: "claude-code", label: "X", command: "claude", defaultEffort: "minimal" })).toEqual({
      problems: ["defaultEffort 不适用该类型"],
    });
    expect(parseAgentSave({ id: "x", kind: "acp", label: "X", command: "a", defaultEffort: "high" })).toEqual({
      problems: ["defaultEffort 不适用该类型"],
    });
    expect(parseAgentSave({ id: "x", kind: "codex", label: "X", command: "codex", defaultEffort: "minimal" })).toMatchObject({
      entry: { defaultEffort: "minimal" },
    });
  });

  it("keeps kind for existing entries and rejects kind changes", () => {
    const existing: AgentEntry = { id: "my-claude", kind: "claude-code", label: "旧", command: "claude", args: [], preset: false };
    expect(parseAgentSave({ id: "my-claude", label: "新", command: "claude" }, existing)).toEqual({
      entry: { id: "my-claude", kind: "claude-code", label: "新", command: "claude", args: [], preset: false },
    });
    expect(parseAgentSave({ ...valid, kind: "codex" }, existing)).toEqual({ problems: ["已有 Agent 不能更改类型"] });
  });

  it("reports every problem at once", () => {
    expect(parseAgentSave("nope")).toEqual({ problems: ["Agent 须为对象"] });
    expect(parseAgentSave({ id: "bad id!", kind: "unknown", label: "", command: "", args: "x", models: [""], defaultModel: "x".repeat(121) })).toEqual({
      problems: [
        "id 须为 1-64 位字母、数字、- 或 _",
        "kind 不合法",
        "label 须为 1-100 字符",
        "command 须为 1-500 字符",
        "args 须为字符串数组",
        "models 每项须为 1-120 字符的字符串",
        "defaultModel 最长 120 字符",
      ],
    });
    expect(parseAgentSave({ ...valid, defaultPermissionMode: "full-access" })).toEqual({ problems: ["defaultPermissionMode 不适用该类型"] });
    expect(parseAgentSave({ id: "a", kind: "acp", label: "A", command: "a", defaultPermissionMode: "default" })).toEqual({
      problems: ["defaultPermissionMode 不适用该类型"],
    });
    expect(parseAgentSave({ ...valid, args: ["a".repeat(1001)], models: new Array(51).fill("m") })).toEqual({
      problems: ["args 每项须为 1-1000 字符的字符串", "models 最多 50 项"],
    });
  });
});

describe("createAgentDirectory", () => {
  it("round-trips entries on disk and reopens cold", async () => {
    const dataDir = tmpDir();
    const first = directory(dataDir);
    expect(first.list()).toEqual([]);
    const entry = { ...(parseAgentSave(valid) as { entry: AgentEntry }).entry };
    await first.save(entry);
    await first.save({ ...entry, id: "second", label: "第二个" });
    const cold = directory(dataDir);
    expect(cold.ids()).toEqual(["my-claude", "second"]);
    expect(cold.get("my-claude")).toEqual(entry);
    expect(cold.get("missing")).toBeUndefined();
    expect(await cold.remove("missing")).toBe(false);
    expect(await cold.remove("second")).toBe(true);
    expect(cold.ids()).toEqual(["my-claude"]);
  });

  it("tolerates the legacy files field on read, rejects non-empty ones, and drops it on write-back", async () => {
    const dataDir = tmpDir();
    const dir = directory(dataDir);
    const base = (parseAgentSave(valid) as { entry: AgentEntry }).entry;
    await dir.save(base);
    writeFileSync(join(dataDir, "agents", "legacy.json"), JSON.stringify({ ...base, id: "legacy", files: [] }));
    writeFileSync(join(dataDir, "agents", "deps.json"), JSON.stringify({ ...base, id: "deps", files: ["/opt/x"] }));
    expect(dir.get("legacy")).toEqual({ ...base, id: "legacy" });
    expect(dir.get("legacy")).not.toHaveProperty("files");
    expect(dir.get("deps")).toBeUndefined();
    expect(warnings.at(-1)).toContain("files 须为空数组");
  });

  it("skips invalid records with a warning but keeps them removable", async () => {
    const dataDir = tmpDir();
    const dir = directory(dataDir);
    await dir.save({ ...(parseAgentSave(valid) as { entry: AgentEntry }).entry });
    writeFileSync(join(dataDir, "agents", "broken.json"), JSON.stringify({ id: "broken", kind: "nope" }));
    writeFileSync(join(dataDir, "agents", "preset.json"), JSON.stringify({ ...(parseAgentSave(valid) as { entry: AgentEntry }).entry, id: "preset", preset: true }));
    writeFileSync(join(dataDir, "agents", "extra.json"), JSON.stringify({ ...(parseAgentSave(valid) as { entry: AgentEntry }).entry, id: "extra", bogus: 1 }));
    expect(dir.ids()).toEqual(["broken", "extra", "my-claude", "preset"]);
    expect(dir.list().map((entry) => entry.id)).toEqual(["my-claude"]);
    expect(warnings).toHaveLength(3);
    expect(warnings[0]).toContain("broken");
    expect(warnings[1]).toContain("未知字段 bogus");
    expect(warnings[2]).toContain("preset 须为 false");
    expect(dir.get("broken")).toBeUndefined();
    expect(warnings).toHaveLength(4);
    expect(await dir.remove("broken")).toBe(true);
    expect(dir.ids()).toEqual(["extra", "my-claude", "preset"]);
  });
});
