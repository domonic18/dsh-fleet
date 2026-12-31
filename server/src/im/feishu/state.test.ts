import { mkdtempSync, readFileSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { clearState, readState, stateProblems, writeState } from "./state.js";
import type { FeishuState } from "./state.js";

const STATE: FeishuState = {
  appId: "cli_app1",
  profileName: "fleet-cli_app1",
  brand: "feishu",
  ownerOpenId: "ou_owner",
  ownerName: "张三",
  botName: "DSH Fleet",
  createdAt: "2026-12-31T00:00:00.000Z",
};

describe("飞书通道状态文件", () => {
  it("0600 落盘、读回、清除", () => {
    const dir = mkdtempSync(join(tmpdir(), "fleet-feishu-"));
    writeState(dir, STATE);
    expect(readState(dir)).toEqual(STATE);
    if (process.platform !== "win32") expect(statSync(join(dir, "feishu.json")).mode & 0o777).toBe(0o600);
    expect(JSON.parse(readFileSync(join(dir, "feishu.json"), "utf8"))).not.toHaveProperty("appSecret");
    clearState(dir);
    expect(readState(dir)).toBeUndefined();
  });

  it("损坏与含密钥字段的状态文件都不认", () => {
    const dir = mkdtempSync(join(tmpdir(), "fleet-feishu-"));
    const warn = vi.fn();
    expect(readState(dir, warn)).toBeUndefined();
    expect(stateProblems({ ...STATE, appSecret: "x" })).toContain("状态文件不得含密钥字段");
    expect(stateProblems({ ...STATE, brand: "ding" })).toContain("brand 无效");
    expect(stateProblems({ ...STATE, ownerOpenId: "" })).toContain("ownerOpenId 无效");
    expect(stateProblems([])).toEqual(["记录不是对象"]);
  });
});
