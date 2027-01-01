import { describe, expect, it } from "vitest";
import {
  conversationProblems,
  transcriptKey,
  transcriptProblems,
  workspaceId,
  workspaceName,
  workspaceProblems,
} from "./store-records.js";

const AT = "2026-12-26T00:00:00.000Z";

function workspace(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  const path = "/tmp/project";
  return { id: workspaceId(path), path, name: "project", addedAt: AT, ...overrides };
}

function conversation(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    id: "conv-1",
    workspaceId: workspaceId("/tmp/project"),
    agentId: "claude-code",
    kind: "claude-code",
    title: "",
    createdAt: AT,
    updatedAt: AT,
    status: "idle",
    ...overrides,
  };
}

describe("derived ids and names", () => {
  it("derives deterministic workspace ids and fs-relative transcript keys", () => {
    expect(workspaceId("/tmp/project")).toMatch(/^[0-9a-f]{64}$/);
    expect(workspaceId("/tmp/project")).toBe(workspaceId("/tmp/project"));
    expect(workspaceId("/tmp/a")).not.toBe(workspaceId("/tmp/b"));
    expect(transcriptKey("conv-1", 1)).toBe("conv-1/0000000001");
    expect(transcriptKey("conv-1", 1)).not.toBe(transcriptKey("conv-1", 2));
    expect(transcriptKey("conv-1", 1)).not.toBe(transcriptKey("conv-2", 1));
  });

  it("rejects transcript keys that could escape the conversation directory", () => {
    expect(() => transcriptKey("../etc", 1)).toThrow("conversationId 不合法");
    expect(() => transcriptKey("a/b", 1)).toThrow("conversationId 不合法");
    expect(() => transcriptKey("", 1)).toThrow("conversationId 不合法");
  });

  it("uses the last path segment as workspace name", () => {
    expect(workspaceName("/tmp/project")).toBe("project");
    expect(workspaceName("/")).toBe("/");
    expect(workspaceName("/tmp/project/")).toBe("project");
  });
});

describe("workspaceProblems", () => {
  it("accepts a valid workspace and reports invalid fields", () => {
    expect(workspaceProblems(workspace())).toEqual([]);
    expect(workspaceProblems(workspace({ id: "bad" }))).toContain("id 须为 64 位 hex");
    expect(workspaceProblems(workspace({ path: "/tmp/project/" }))).toContain("path 须为规范化绝对路径");
    expect(workspaceProblems(workspace({ name: "" }))).toContain("name 须为非空字符串");
    expect(workspaceProblems(workspace({ addedAt: "2026-12-26" }))).toContain("addedAt 须为 ISO 毫秒时间");
    expect(workspaceProblems({ ...workspace(), extra: 1 })).toContain("未知字段 extra");
    expect(workspaceProblems(null)).toEqual(["工作区记录不是对象"]);
  });

  it("accepts optional pinned/group and rejects invalid values", () => {
    expect(workspaceProblems(workspace({ pinned: true, group: "fleet" }))).toEqual([]);
    expect(workspaceProblems(workspace({ pinned: "yes" }))).toContain("pinned 须为布尔");
    expect(workspaceProblems(workspace({ group: "" }))).toContain("group 须为非空字符串");
  });

  it("accepts optional avatar icon/color and rejects empty values", () => {
    expect(workspaceProblems(workspace({ avatarIcon: "rocket", avatarColor: "#3b82f6" }))).toEqual([]);
    expect(workspaceProblems(workspace({ avatarIcon: "" }))).toContain("avatarIcon 须为非空字符串");
    expect(workspaceProblems(workspace({ avatarColor: 1 }))).toContain("avatarColor 须为非空字符串");
  });
});

describe("conversationProblems", () => {
  it("accepts a valid conversation with optional fields", () => {
    expect(conversationProblems(conversation())).toEqual([]);
    expect(conversationProblems(conversation({ agentSessionRef: "s1", model: "m", resolvedModel: "m2", permissionMode: "plan", effort: "high" }))).toEqual(
      [],
    );
    expect(conversationProblems(conversation({ pinned: true }))).toEqual([]);
    expect(conversationProblems(conversation({ deletedAt: AT }))).toEqual([]);
    expect(conversationProblems(conversation({ lastSeenAt: AT }))).toEqual([]);
    expect(conversationProblems(conversation({ queued: [{ text: "hi" }, { text: "yo", attachmentIds: ["a1"] }] }))).toEqual([]);
    const originDetail = { channel: "feishu", senderId: "ou_1", chatId: "oc_1", messageId: "om_1" };
    expect(conversationProblems(conversation({ queued: [{ text: "hi", origin: "im", originDetail }] }))).toEqual([]);
    expect(conversationProblems(conversation({ preview: "最近一句" }))).toEqual([]);
  });

  it("reports invalid values", () => {
    expect(conversationProblems(conversation({ id: "" }))).toContain("id 须为安全标识符（字母数字、-、_，不超过 64 字符）");
    expect(conversationProblems(conversation({ id: "../escape" }))).toContain("id 须为安全标识符（字母数字、-、_，不超过 64 字符）");
    expect(conversationProblems(conversation({ workspaceId: "x" }))).toContain("workspaceId 须为 64 位 hex");
    expect(conversationProblems(conversation({ kind: "other" }))).toContain("kind 不合法");
    expect(conversationProblems(conversation({ status: "running2" }))).toContain("status 不合法");
    expect(conversationProblems(conversation({ createdAt: "x" }))).toContain("createdAt 须为 ISO 毫秒时间");
    expect(conversationProblems(conversation({ deletedAt: "x" }))).toContain("deletedAt 须为 ISO 毫秒时间");
    expect(conversationProblems(conversation({ lastSeenAt: "x" }))).toContain("lastSeenAt 须为 ISO 毫秒时间");
    expect(conversationProblems(conversation({ title: undefined }))).toContain("title 须为字符串");
    expect(conversationProblems(conversation({ agentSessionRef: "" }))).toContain("agentSessionRef 须为非空字符串");
    expect(conversationProblems(conversation({ pinned: 1 }))).toContain("pinned 须为布尔");
    expect(conversationProblems(conversation({ queued: "x" }))).toContain("queued 须为数组");
    expect(conversationProblems(conversation({ queued: [1] }))).toContain("queued 项须为对象");
    expect(conversationProblems(conversation({ queued: [{ text: 1 }] }))).toContain("queued.text 须为字符串");
    expect(conversationProblems(conversation({ queued: [{ text: "hi", attachmentIds: [1] }] }))).toContain("queued.attachmentIds 须为字符串数组");
    expect(conversationProblems(conversation({ queued: [{ text: "hi", extra: true }] }))).toContain("queued 未知字段 extra");
    expect(conversationProblems(conversation({ queued: [{ text: "hi", origin: 1 }] }))).toContain("queued.origin 须为字符串");
    expect(conversationProblems(conversation({ queued: [{ text: "hi", originDetail: "feishu" }] }))).toContain("queued.originDetail 字段须为字符串");
    expect(conversationProblems(conversation({ queued: [{ text: "hi", originDetail: { channel: "feishu" } }] }))).toContain("queued.originDetail 字段须为字符串");
    expect(conversationProblems(conversation({ queued: [{ text: "hi", originDetail: { channel: "feishu", senderId: 1, chatId: "oc_1", messageId: "om_1" } }] }))).toContain(
      "queued.originDetail 字段须为字符串",
    );
    expect(conversationProblems(conversation({ preview: 1 }))).toContain("preview 须为字符串");
    expect(conversationProblems({ ...conversation(), seen: true })).toContain("未知字段 seen");
  });
});

describe("transcriptProblems", () => {
  it("accepts a valid event record", () => {
    const record = { conversationId: "conv-1", seq: 1, at: AT, event: { type: "turn-start" } };
    expect(transcriptProblems(record)).toEqual([]);
    expect(transcriptProblems({ ...record, seq: 0 })).toEqual([]);
    expect(transcriptProblems({ ...record, event: { type: "item-start", itemId: "i1", kind: "tool" } })).toEqual([]);
  });

  it("reports invalid records", () => {
    const record = { conversationId: "conv-1", seq: 1, at: AT, event: { type: "turn-start" } };
    expect(transcriptProblems({ ...record, seq: -1 })).toContain("seq 须为非负整数");
    expect(transcriptProblems({ ...record, seq: 1.5 })).toContain("seq 须为非负整数");
    expect(transcriptProblems({ ...record, at: "bad" })).toContain("at 须为 ISO 毫秒时间");
    expect(transcriptProblems({ ...record, event: { type: "mystery" } })).toContain("event.type 不合法");
    expect(transcriptProblems({ ...record, event: [] })).toContain("event 须为对象");
    expect(transcriptProblems({ ...record, extra: 1 })).toContain("未知字段 extra");
  });
});
