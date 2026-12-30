import { spawn } from "node:child_process";
import { delimiter, dirname, join } from "node:path";
import { NPM_KILL_GRACE_MS } from "../shared/process.js";
import { executableFile } from "./fs-list.js";
import { cleanDiagnostic, failureCodeOf, isScriptFailure } from "./install-diagnostics.js";
import { createLineBuffer } from "./line-buffer.js";
import { INSTALL_TAIL_LINES } from "./limits.js";

const NPM_FALLBACKS = ["/opt/homebrew/bin/npm", "/usr/local/bin/npm"];
const STDOUT_LIMIT = 16_000;

// launchd/CI 的 PATH 往往不含 brew 目录，兜底探测两处常见位置
export function findNpm(env: NodeJS.ProcessEnv, fallbacks: readonly string[] = NPM_FALLBACKS): string | undefined {
  const dirs = String(env.PATH ?? "")
    .split(delimiter)
    .filter((part) => part.length > 0);
  return [...dirs.map((dir) => join(dir, "npm")), ...fallbacks].find(executableFile);
}

export interface NpmRunResult {
  code: number | null;
  aborted: boolean;
  stdout: string;
  tail: string[];
  failureCode?: string;
  scriptFailure: boolean;
}

export interface NpmRunOptions {
  env: NodeJS.ProcessEnv;
  cwd?: string;
  signal?: AbortSignal;
  timeoutMs?: number;
  killGraceMs?: number;
  onLine?(line: string): void;
}

// npm 自成一个进程组，取消时整组 SIGTERM → 宽限 → SIGKILL，安装脚本起的孙进程一并回收
export function runNpm(npmPath: string, args: string[], options: NpmRunOptions): Promise<NpmRunResult> {
  return new Promise((resolve) => {
    const tail: string[] = [];
    let stdout = "";
    let failureCode: string | undefined;
    let scriptFailure = false;
    let aborted = false;
    let pid: number | undefined;
    let killTimer: NodeJS.Timeout | undefined;
    let timeoutTimer: NodeJS.Timeout | undefined;
    const grouped = process.platform !== "win32";

    const result = (code: number | null): NpmRunResult => {
      const base = { code: aborted ? null : code, aborted, stdout, tail, scriptFailure };
      return failureCode === undefined ? base : { ...base, failureCode };
    };
    const keep = (sink: "stdout" | "stderr") => (raw: string) => {
      const line = cleanDiagnostic(raw);
      failureCode ??= failureCodeOf(line);
      scriptFailure ||= isScriptFailure(line);
      if (sink === "stdout" && stdout.length < STDOUT_LIMIT) stdout += `${line}\n`;
      tail.push(line);
      if (tail.length > INSTALL_TAIL_LINES) tail.shift();
      options.onLine?.(line);
    };
    const out = createLineBuffer(keep("stdout"));
    const err = createLineBuffer(keep("stderr"));
    const cleanup = (): void => {
      if (killTimer !== undefined) clearTimeout(killTimer);
      if (timeoutTimer !== undefined) clearTimeout(timeoutTimer);
      options.signal?.removeEventListener("abort", onAbort);
    };
    const finish = (code: number | null): void => {
      cleanup();
      resolve(result(code));
    };
    const killGroup = (signal: NodeJS.Signals): void => {
      if (pid === undefined) return;
      try {
        if (grouped) process.kill(-pid, signal);
        else process.kill(pid, signal);
      } catch {
        /* 已退出 */
      }
    };
    const onAbort = (): void => {
      aborted = true;
      killGroup("SIGTERM");
      killTimer = setTimeout(() => killGroup("SIGKILL"), options.killGraceMs ?? NPM_KILL_GRACE_MS);
      killTimer.unref();
    };

    if (options.signal?.aborted) {
      resolve(result(null));
      return;
    }
    options.signal?.addEventListener("abort", onAbort, { once: true });
    if (options.timeoutMs !== undefined) {
      timeoutTimer = setTimeout(onAbort, options.timeoutMs);
      timeoutTimer.unref();
    }
    // npm 是 `#!/usr/bin/env node` 脚本：把它所在目录放到 PATH 最前，保证解析到同目录的 node
    const env = { ...options.env, PATH: `${dirname(npmPath)}${delimiter}${String(options.env.PATH ?? "")}` };
    try {
      const child = spawn(npmPath, args, { cwd: options.cwd, env, stdio: ["ignore", "pipe", "pipe"], detached: grouped });
      pid = child.pid;
      if (child.stdout !== null) {
        child.stdout.setEncoding("utf8");
        child.stdout.on("data", out.push);
      }
      if (child.stderr !== null) {
        child.stderr.setEncoding("utf8");
        child.stderr.on("data", err.push);
      }
      child.on("error", (error: Error) => {
        out.flush();
        err.flush();
        tail.push(cleanDiagnostic(error.message));
        finish(null);
      });
      child.on("close", (code) => {
        out.flush();
        err.flush();
        finish(code);
      });
    } catch (error) {
      tail.push(cleanDiagnostic(error instanceof Error ? error.message : String(error)));
      cleanup();
      resolve(result(null));
    }
  });
}
