import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import type { Region } from "./register.js";

// 通道状态（不含密钥）：密钥只住在 lark-cli 的 fleet-<appId> profile 里
export interface FeishuState {
  appId: string;
  profileName: string;
  brand: Region;
  ownerOpenId: string;
  botName: string;
  createdAt: string;
  ownerName?: string;
  tenantName?: string;
}

function text(value: unknown): value is string {
  return typeof value === "string" && value.length > 0 && value.length <= 200;
}

export function stateProblems(raw: unknown): string[] {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) return ["记录不是对象"];
  const record = raw as Record<string, unknown>;
  const problems: string[] = [];
  for (const key of ["appId", "profileName", "ownerOpenId", "botName", "createdAt"] as const) {
    if (!text(record[key])) problems.push(`${key} 无效`);
  }
  if (record.brand !== "feishu" && record.brand !== "lark") problems.push("brand 无效");
  if (record.ownerName !== undefined && !text(record.ownerName)) problems.push("ownerName 无效");
  if (record.tenantName !== undefined && !text(record.tenantName)) problems.push("tenantName 无效");
  if (Object.keys(record).some((key) => key.toLowerCase().includes("secret"))) problems.push("状态文件不得含密钥字段");
  return problems;
}

export function readState(dir: string, warn?: (text: string) => void): FeishuState | undefined {
  let raw: string;
  try {
    raw = readFileSync(join(dir, "feishu.json"), "utf8");
  } catch {
    return undefined;
  }
  try {
    const parsed: unknown = JSON.parse(raw);
    const problems = stateProblems(parsed);
    if (problems.length > 0) {
      warn?.(`飞书通道状态文件无效：${problems.join("；")}`);
      return undefined;
    }
    return parsed as FeishuState;
  } catch {
    warn?.("飞书通道状态文件损坏，已忽略");
    return undefined;
  }
}

export function writeState(dir: string, state: FeishuState): void {
  const path = join(dir, "feishu.json");
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, JSON.stringify(state, null, 2), { encoding: "utf8", mode: 0o600 });
}

export function clearState(dir: string): void {
  rmSync(join(dir, "feishu.json"), { force: true });
}
