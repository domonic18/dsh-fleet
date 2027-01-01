import { describe, expect, it } from "vitest";
import { imPermissionProblem, safePermissionMode } from "./policy.js";
import type { ConversationRecord } from "../agents/types.js";

function conversation(overrides: Partial<ConversationRecord> = {}): ConversationRecord {
  return {
    id: "conv-1",
    workspaceId: "ws-1",
    agentId: "claude-code",
    kind: "claude-code",
    title: "",
    createdAt: "2026-01-01T00:00:00.000Z",
    updatedAt: "2026-01-01T00:00:00.000Z",
    status: "idle",
    ...overrides,
  };
}

describe("IM 权限收紧", () => {
  it("提权模式拒绝绑定与发送", () => {
    expect(imPermissionProblem(conversation({ permissionMode: "bypassPermissions" }))).toContain("bypassPermissions");
    expect(imPermissionProblem(conversation({ kind: "codex", agentId: "codex", permissionMode: "full-access" }))).toContain("full-access");
  });

  it("其它模式放行", () => {
    for (const mode of [undefined, "", "default", "acceptEdits", "plan", "read-only", "auto"]) {
      const record = conversation();
      if (mode !== undefined) record.permissionMode = mode;
      expect(imPermissionProblem(record)).toBeUndefined();
    }
  });

  it("空权限模式按协议家族落成安全档位，ACP 无权限模式不动", () => {
    expect(safePermissionMode("claude-code")).toBe("default");
    expect(safePermissionMode("workbuddy")).toBe("default");
    expect(safePermissionMode("codex")).toBe("auto");
    expect(safePermissionMode("acp")).toBeUndefined();
  });
});
