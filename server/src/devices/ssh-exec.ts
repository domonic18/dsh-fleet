import { runCommand } from "../shared/run-command.js";
import { SSH_CONNECT_TIMEOUT_S, sshConnectionArgs, sshConnectionEnv } from "./ssh-target.js";
import type { DeviceRecord } from "./types.js";

export interface SshExecResult {
  code: number | null;
  stdout: string;
  stderr: string;
}

export type SshExec = (device: DeviceRecord, remoteCommand: string, options?: { input?: Buffer; timeoutMs?: number }) => Promise<SshExecResult>;

// 远端命令以单个 argv 传给 ssh；调用方只拼固定常量、内容 hash 与过校验的整数 / 版本号（目标已过 deviceProblems 校验），不接受用户自由输入
export const sshExec: SshExec = (device, remoteCommand, options = {}) =>
  runCommand("ssh", ["-o", `ConnectTimeout=${SSH_CONNECT_TIMEOUT_S}`, ...sshConnectionArgs(device), remoteCommand], {
    ...(options.input !== undefined ? { input: options.input } : {}),
    ...(options.timeoutMs !== undefined ? { timeoutMs: options.timeoutMs } : {}),
    defaultTimeoutMs: 30_000,
    env: { ...process.env, ...sshConnectionEnv(device) },
  });

