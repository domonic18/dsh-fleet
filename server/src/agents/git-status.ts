import { spawn as nodeSpawn } from "node:child_process";
import { normalizeWorkspacePath } from "./paths.js";

const TIMEOUT_MS = 5_000;
import { SHORT_KILL_GRACE_MS } from "../shared/process.js";
const MAX_OUTPUT_BYTES = 4 * 1024 * 1024;
const MAX_ENTRIES = 20_000;

export type GitStatusCode = "M" | "A" | "D" | "R" | "U" | "?";

export interface GitStatusEntry {
  path: string;
  code: GitStatusCode;
  from?: string;
}

export type GitStatusResult =
  | { kind: "repository"; root: string; entries: GitStatusEntry[]; truncated: boolean }
  | { kind: "unavailable"; reason: "not-repository" | "git-unavailable" | "failed" | "timeout" | "too-large"; detail?: string };

export interface GitProcess {
  stdout: { on(event: "data", listener: (chunk: Buffer) => void): unknown };
  stderr: { on(event: "data", listener: (chunk: Buffer) => void): unknown };
  on(event: "error", listener: (error: Error) => void): unknown;
  on(event: "close", listener: (code: number | null) => void): unknown;
  kill(signal?: NodeJS.Signals): boolean;
}

export type GitSpawnFn = (args: string[], cwd: string) => GitProcess;

export function defaultGitSpawn(args: string[], cwd: string): GitProcess {
  // GIT_OPTIONAL_LOCKS：只读 status 不刷新索引，避免和 Agent 正在跑的 git 抢 index.lock
  const child = nodeSpawn("git", args, { cwd, env: { ...process.env, GIT_OPTIONAL_LOCKS: "0" }, stdio: ["ignore", "pipe", "pipe"] });
  return child as unknown as GitProcess;
}

export interface GitStatus {
  (path: string): Promise<GitStatusResult>;
}

interface RunResult {
  code: number | null;
  stdout: string;
  stderr: string;
  timedOut: boolean;
  tooLarge: boolean;
}

// XY → 单字母状态（VS Code 徽标语义）：冲突 > 重命名/复制 > 删除 > 新增 > 修改
export function statusCode(x: string, y: string): GitStatusCode | undefined {
  if (x === "?" || y === "?") return "?";
  if (x === "!" || y === "!") return undefined;
  if (x === "U" || y === "U" || (x === "D" && y === "D") || (x === "A" && y === "A")) return "U";
  if (x === "R" || y === "R" || x === "C" || y === "C") return "R";
  if (x === "D" || y === "D") return "D";
  if (x === "A" || y === "A") return "A";
  return "M";
}

// `git status --porcelain=v1 -z`：NUL 分隔，`XY path`，重命名/复制后随一个原路径 token
export function parseStatusZ(output: string): GitStatusEntry[] {
  const tokens = output.split("\0");
  const entries: GitStatusEntry[] = [];
  for (let i = 0; i < tokens.length; i++) {
    const token = tokens[i];
    if (token === undefined || token.length < 4) continue;
    const code = statusCode(token[0]!, token[1]!);
    const path = token.slice(3);
    if (code === undefined || path.length === 0) continue;
    const renamed = code === "R" ? tokens[i + 1] : undefined;
    if (renamed !== undefined) i += 1;
    entries.push(renamed === undefined ? { path, code } : { path, code, from: renamed });
  }
  return entries;
}

function runGit(spawn: GitSpawnFn, args: string[], cwd: string, timeoutMs: number): Promise<RunResult> {
  return new Promise((resolve, reject) => {
    let settled = false;
    const finish = (result: RunResult): void => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve(result);
    };
    const fail = (error: Error): void => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      reject(error);
    };
    let child: GitProcess;
    try {
      child = spawn(args, cwd);
    } catch (error) {
      fail(error instanceof Error ? error : new Error(String(error)));
      return;
    }
    const out: Buffer[] = [];
    const err: Buffer[] = [];
    let bytes = 0;
    let tooLarge = false;
    let timedOut = false;
    child.stdout.on("data", (chunk: Buffer) => {
      bytes += chunk.length;
      if (bytes > MAX_OUTPUT_BYTES) {
        tooLarge = true;
        child.kill("SIGKILL");
        return;
      }
      out.push(chunk);
    });
    child.stderr.on("data", (chunk: Buffer) => err.push(chunk));
    child.on("error", fail);
    const timer = setTimeout(() => {
      timedOut = true;
      child.kill("SIGTERM");
      const killer = setTimeout(() => child.kill("SIGKILL"), SHORT_KILL_GRACE_MS);
      killer.unref();
    }, timeoutMs);
    timer.unref();
    child.on("close", (code) =>
      finish({ code, stdout: Buffer.concat(out).toString("utf8"), stderr: Buffer.concat(err).toString("utf8"), timedOut, tooLarge }),
    );
  });
}

type UnavailableReason = Extract<GitStatusResult, { kind: "unavailable" }>["reason"];

function unavailable(reason: UnavailableReason, detail?: string): GitStatusResult {
  if (detail === undefined || detail.length === 0) return { kind: "unavailable", reason };
  return { kind: "unavailable", reason, detail };
}

function detailOf(text: string): string | undefined {
  const trimmed = text.trim().slice(0, 200);
  return trimmed.length === 0 ? undefined : trimmed;
}

function errorText(error: unknown): string {
  return detailOf(error instanceof Error ? error.message : String(error)) ?? "未知错误";
}

export function createGitStatus(options: {
  commandPath: (command: string) => string | undefined;
  spawn?: GitSpawnFn;
  timeoutMs?: number;
}): GitStatus {
  const spawn = options.spawn ?? defaultGitSpawn;
  const timeoutMs = options.timeoutMs ?? TIMEOUT_MS;
  return async (inputPath) => {
    const path = normalizeWorkspacePath(inputPath);
    if (path === undefined) return unavailable("failed", "路径须为绝对路径");
    if (options.commandPath("git") === undefined) return unavailable("git-unavailable");
    let head: RunResult;
    try {
      head = await runGit(spawn, ["rev-parse", "--show-toplevel"], path, timeoutMs);
    } catch (error) {
      return unavailable("failed", errorText(error));
    }
    if (head.timedOut) return unavailable("timeout");
    if (head.code !== 0) {
      // rev-parse 在非仓库目录退出 128；其他致命错误（权限等）同样走这里，对用户都是「不可用」
      return unavailable(head.code === 128 ? "not-repository" : "failed", detailOf(head.stderr));
    }
    const root = head.stdout.trim();
    if (root.length === 0) return unavailable("failed", "rev-parse 未返回仓库根目录");
    let status: RunResult;
    try {
      status = await runGit(spawn, ["status", "--porcelain=v1", "-z", "--untracked-files=all"], path, timeoutMs);
    } catch (error) {
      return unavailable("failed", errorText(error));
    }
    if (status.timedOut) return unavailable("timeout");
    if (status.tooLarge) return unavailable("too-large");
    if (status.code !== 0) return unavailable("failed", detailOf(status.stderr));
    const entries = parseStatusZ(status.stdout);
    return { kind: "repository", root, entries: entries.slice(0, MAX_ENTRIES), truncated: entries.length > MAX_ENTRIES };
  };
}
