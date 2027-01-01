import { spawn } from "node:child_process";
import type { ChildProcess } from "node:child_process";
import { SHORT_KILL_GRACE_MS } from "../../shared/process.js";

export const LARK_CLI = "lark-cli";

const OUTPUT_LIMIT = 64 * 1024;
const TIMEOUT_MS = 15_000;

export interface CliResult {
  code: number | null;
  stdout: string;
  stderr: string;
}

export interface LarkCli {
  // 一次性调用：发消息、改消息、profile、停总线
  run(args: string[], options?: { input?: string; timeoutMs?: number }): Promise<CliResult>;
  // 长驻调用：event consume，调用方负责一直读 stdout 与 stderr
  spawn(args: string[]): ChildProcess;
}

export interface LarkCliOptions {
  command?: string;
  // 拼在参数最前面：单测把 command 换成 node、prefix 换成假脚本路径
  prefix?: readonly string[];
}

// lark-cli 是本机外部工具：原样继承环境与 HOME，不拼 shell，不写任何配置
export function createLarkCli(options: LarkCliOptions = {}): LarkCli {
  const command = options.command ?? LARK_CLI;
  const prefix = options.prefix ?? [];

  function run(args: string[], options: { input?: string; timeoutMs?: number } = {}): Promise<CliResult> {
    return new Promise((resolve) => {
      const child = spawn(command, [...prefix, ...args], {
        env: process.env,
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
      }, options.timeoutMs ?? TIMEOUT_MS);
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
      child.on("close", (code) => finish(code));
      if (options.input !== undefined) {
        child.stdin?.on("error", () => undefined);
        child.stdin?.end(options.input);
      }
    });
  }

  // WP0 实测：lark-cli event consume 把 stdin EOF 当退出信号（为 AI 子进程调用方设计），
  // 长驻消费进程的 stdin 必须保持打开、永不 end；停止走 SIGTERM
  return { run, spawn: (args) => spawn(command, [...prefix, ...args], { env: process.env, stdio: ["pipe", "pipe", "pipe"] }) };
}

// 失败原因只留首行：stderr 可能很长，别把整段塞进状态与告警
export function cliFailure(action: string, result: CliResult): Error {
  const detail = (result.stderr.trim() || result.stdout.trim()).split(/\r?\n/)[0] ?? "";
  const reason = result.code === null ? "命令未正常结束（超时或不存在）" : `退出码 ${String(result.code)}`;
  return new Error(`${action}失败：${reason}${detail.length > 0 ? ` · ${detail.slice(0, 200)}` : ""}`);
}
