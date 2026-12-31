import { isSafeId } from "../agents/ids.js";

// runner 默认端口：固定默认、被占用自动顺延，不入 UI 与设备配置（实际地址由远端 host.json 回报）
export const DEFAULT_RUNNER_PORT = 8900;

// 设备 = 一台经 SSH 管理的远程主机；记录不含端口与密钥（端口固定默认并自动顺延，密钥走 ssh agent）
export interface DeviceRecord {
  id: string;
  name: string;
  sshHost: string;
  remoteDir: string;
  addedAt: string;
}

export type DeviceStatus = "offline" | "connecting" | "online" | "error";

export interface DeviceView extends DeviceRecord {
  status: DeviceStatus;
  detail?: string;
  localPort?: number;
}

export const DEVICE_KEYS = ["id", "name", "sshHost", "remoteDir", "addedAt"] as const;

// 只认 ~/.ssh/config 的 Host 别名：保守字符集，别名本身会作为 ssh 的单个 argv 元素传递
const SSH_ALIAS = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$/;

export function validSshAlias(value: unknown): value is string {
  return typeof value === "string" && SSH_ALIAS.test(value);
}

export function deviceProblems(record: DeviceRecord): string[] {
  const problems: string[] = [];
  const keys = Object.keys(record).sort();
  if (keys.join(",") !== [...DEVICE_KEYS].sort().join(",")) problems.push("未知或缺失字段");
  if (!isSafeId(record.id)) problems.push("id 不合法");
  if (typeof record.name !== "string" || record.name.length === 0 || record.name.length > 64) problems.push("name 须为 1–64 字符");
  if (!validSshAlias(record.sshHost)) problems.push("sshHost 须为 ~/.ssh/config 的 Host 别名");
  if (typeof record.remoteDir !== "string" || record.remoteDir.length === 0 || record.remoteDir.length > 200) problems.push("remoteDir 须为 1–200 字符");
  if (typeof record.addedAt !== "string" || record.addedAt.length === 0) problems.push("addedAt 缺失");
  return problems;
}
