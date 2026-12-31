import { isSafeId } from "../agents/ids.js";

// runner 默认端口：固定默认、被占用自动顺延，不入 UI 与设备配置（实际地址由远端 host.json 回报）
export const DEFAULT_RUNNER_PORT = 8900;

export type DeviceAuthMethod = "agent" | "identity" | "password";

// 设备 = 一台经 SSH 管理的远程主机。密码只落本机设备表（0600），从 DeviceView 剥离、不进命令行与日志
export interface DeviceRecord {
  id: string;
  name: string;
  // ~/.ssh/config 的 Host 别名或主机名 / IP（不含 user@ 与端口，添加时已解析拆分）
  sshHost: string;
  remoteDir: string;
  addedAt: string;
  username?: string;
  port?: number;
  // 缺省 = agent（ssh agent / ~/.ssh/config 既有配置）
  authMethod?: DeviceAuthMethod;
  identityFile?: string;
  password?: string;
  // 用户主动断开过：重启服务后也不自动连接，直到再次点「连接」
  paused?: boolean;
}

export type DeviceStatus = "offline" | "connecting" | "online" | "error";

export interface DeviceView extends Omit<DeviceRecord, "password"> {
  status: DeviceStatus;
  detail?: string;
  localPort?: number;
}

export const DEVICE_KEYS = ["id", "name", "sshHost", "remoteDir", "addedAt"] as const;
const DEVICE_OPTIONAL_KEYS = ["username", "port", "authMethod", "identityFile", "password", "paused"] as const;

// 保守字符集：主机与用户名最终都作为 ssh 的单个 argv 元素传递
const HOST = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,253}$/;
const USER = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,31}$/;

export function validSshHost(value: unknown): value is string {
  return typeof value === "string" && HOST.test(value);
}

export interface SshDestination {
  host: string;
  username?: string;
  port?: number;
}

// 接受 `alias`、`user@host`、`host:port`、`user@host:port`、`ssh://user@host:port`（IPv6 暂不支持）
export function parseSshDestination(raw: string): SshDestination | undefined {
  let input = raw.trim();
  if (input.startsWith("ssh://")) input = input.slice(6);
  if (input.length === 0 || input.includes("/") || input.includes("?") || input.includes("#")) return undefined;
  let username: string | undefined;
  const at = input.lastIndexOf("@");
  if (at >= 0) {
    username = input.slice(0, at);
    input = input.slice(at + 1);
    if (!USER.test(username)) return undefined;
  }
  let port: number | undefined;
  const colon = input.lastIndexOf(":");
  if (colon >= 0) {
    const rawPort = input.slice(colon + 1);
    input = input.slice(0, colon);
    if (!/^\d{1,5}$/.test(rawPort)) return undefined;
    port = Number(rawPort);
    if (port < 1 || port > 65535) return undefined;
  }
  if (!HOST.test(input)) return undefined;
  return { host: input, ...(username === undefined ? {} : { username }), ...(port === undefined ? {} : { port }) };
}

export function deviceProblems(record: DeviceRecord): string[] {
  const problems: string[] = [];
  const allowed = new Set<string>([...DEVICE_KEYS, ...DEVICE_OPTIONAL_KEYS]);
  if (Object.keys(record).some((key) => !allowed.has(key)) || DEVICE_KEYS.some((key) => !(key in record))) problems.push("未知或缺失字段");
  if (!isSafeId(record.id)) problems.push("id 不合法");
  if (typeof record.name !== "string" || record.name.length === 0 || record.name.length > 64) problems.push("name 须为 1–64 字符");
  if (!validSshHost(record.sshHost)) problems.push("sshHost 须为 Host 别名或主机名");
  if (typeof record.remoteDir !== "string" || record.remoteDir.length === 0 || record.remoteDir.length > 200) problems.push("remoteDir 须为 1–200 字符");
  if (typeof record.addedAt !== "string" || record.addedAt.length === 0) problems.push("addedAt 缺失");
  if (record.username !== undefined && !USER.test(record.username)) problems.push("username 不合法");
  if (record.port !== undefined && (!Number.isInteger(record.port) || record.port < 1 || record.port > 65535)) problems.push("port 须为 1–65535 整数");
  const auth = record.authMethod ?? "agent";
  if (auth !== "agent" && auth !== "identity" && auth !== "password") problems.push("authMethod 不合法");
  if (auth === "identity") {
    if (typeof record.identityFile !== "string" || record.identityFile.length === 0 || record.identityFile.length > 200 || /[\0\n]/.test(record.identityFile)) {
      problems.push("身份文件路径必填（1–200 字符，不含换行）");
    }
  } else if (record.identityFile !== undefined) problems.push("仅身份文件登录可带 identityFile");
  if (auth === "password") {
    if (typeof record.password !== "string" || record.password.length === 0 || record.password.length > 256 || record.password.includes("\0")) {
      problems.push("密码必填（1–256 字符）");
    }
  } else if (record.password !== undefined) problems.push("仅密码登录可保存密码");
  if (record.paused !== undefined && typeof record.paused !== "boolean") problems.push("paused 须为布尔");
  return problems;
}
