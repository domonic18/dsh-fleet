import { spawn } from "node:child_process";
import { SHORT_KILL_GRACE_MS } from "./process.js";

export const COMMAND_OUTPUT_LIMIT = 64 * 1024;

export interface RunCommandResult {
  code: number | null;
  stdout: string;
  stderr: string;
}

export interface RunCommandOptions {
  input?: string | Buffer;
  env?: NodeJS.ProcessEnv;
  timeoutMs?: number;
  defaultTimeoutMs?: number;
  outputLimit?: number;
}

// 一次性外部命令统一骨架：不拼 shell、超时先 SIGTERM 后宽限 SIGKILL、严格封顶输出、统一 close 收尾（stdout 刷完再 resolve）
export function runCommand(command: string, args: readonly string[], options: RunCommandOptions = {}): Promise<RunCommandResult> {
  const outputLimit = options.outputLimit ?? COMMAND_OUTPUT_LIMIT;
  return new Promise((resolve) => {
    const child = spawn(command, [...args], {
      stdio: [options.input === undefined ? "ignore" : "pipe", "pipe", "pipe"],
      env: options.env ?? process.env,
    });
    let stdout = "";
    let stderr = "";
    let done = false;
    let killTimer: NodeJS.Timeout | undefined;
    const finish = (code: number | null): void => {
      if (done) return;
      done = true;
      clearTimeout(timeout);
      if (killTimer !== undefined) clearTimeout(killTimer);
      resolve({ code, stdout, stderr });
    };
    const timeout = setTimeout(() => {
      child.kill("SIGTERM");
      killTimer = setTimeout(() => child.kill("SIGKILL"), SHORT_KILL_GRACE_MS);
      killTimer.unref();
      finish(null);
    }, options.timeoutMs ?? options.defaultTimeoutMs ?? 30_000);
    timeout.unref();
    child.stdout?.setEncoding("utf8");
    child.stderr?.setEncoding("utf8");
    child.stdout?.on("data", (chunk: string) => {
      const remaining = outputLimit - stdout.length;
      if (remaining > 0) stdout += chunk.slice(0, remaining);
    });
    child.stderr?.on("data", (chunk: string) => {
      const remaining = outputLimit - stderr.length;
      if (remaining > 0) stderr += chunk.slice(0, remaining);
    });
    child.on("error", (error) => {
      if (stderr.length < outputLimit) stderr += String(error).slice(0, outputLimit - stderr.length);
      finish(null);
    });
    child.on("close", (code) => finish(code));
    if (options.input !== undefined) {
      child.stdin?.on("error", () => undefined);
      child.stdin?.end(options.input);
    }
  });
}
