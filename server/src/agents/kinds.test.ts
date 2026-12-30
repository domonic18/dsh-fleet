import { describe, expect, it } from "vitest";
import { AGENT_KINDS, AGENT_KIND_SPECS, EFFORT_LEVELS, kindSpec, PERMISSION_MODES } from "./kinds.js";

describe("kind 表", () => {
  it("每个 kind 都有规格，派生常量与规格逐项一致", () => {
    expect(AGENT_KINDS).toEqual(["claude-code", "codex", "workbuddy", "acp"]);
    for (const kind of AGENT_KINDS) {
      expect(kindSpec(kind)).toBe(AGENT_KIND_SPECS[kind]);
      expect(PERMISSION_MODES[kind]).toEqual([...AGENT_KIND_SPECS[kind].permissionModes]);
      expect(EFFORT_LEVELS[kind]).toEqual([...AGENT_KIND_SPECS[kind].efforts]);
    }
  });
});
