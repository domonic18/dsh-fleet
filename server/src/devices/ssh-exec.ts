import { spawn } from "node:child_process";
import { SHORT_KILL_GRACE_MS } from "../shared/process.js";

export interface SshExecResult {
  code: number | null;
  stdout: string;
  stderr: string;
}

export type SshExec = (alias: string, remoteCommand: string, options?: { input?: Buffer; timeoutMs?: number }) => Promise<SshExecResult>;

const OUTPUT_LIMIT = 64 * 1024;

// 远端命令以单个 argv 传给 ssh；调用方只拼固定常量与内容 hash（别名已过 validSshAlias），不接受用户自由输入
export const sshExec: SshExec = (alias, remoteCommand, options = {}) =>
  new Promise((resolve) => {
    const child = spawn("ssh", ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10", alias, remoteCommand], {
      stdio: [options.input === undefined ? "ignore" : "pipe", "pipe", "pipe"],
    });
    let stdout = "";
    let stderr = "";
    let done = false;
    const finish = (code: number | null): void => {
      if (done) return;
      done = true;
      clearTimeout(timeout);
      resolve({ code, stdout, stderr });
    };
    const timeout = setTimeout(() => {
      child.kill("SIGTERM");
      setTimeout(() => child.kill("SIGKILL"), SHORT_KILL_GRACE_MS).unref();
      finish(null);
    }, options.timeoutMs ?? 30_000);
    timeout.unref();
    child.stdout?.setEncoding("utf8");
    child.stderr?.setEncoding("utf8");
    child.stdout?.on("data", (chunk: string) => {
      if (stdout.length < OUTPUT_LIMIT) stdout += chunk;
    });
    child.stderr?.on("data", (chunk: string) => {
      if (stderr.length < OUTPUT_LIMIT) stderr += chunk;
    });
    child.on("error", (error) => {
      stderr += String(error);
      finish(null);
    });
    child.on("exit", (code) => finish(code));
    if (options.input !== undefined) {
      child.stdin?.on("error", () => undefined);
      child.stdin?.end(options.input);
    }
  });
