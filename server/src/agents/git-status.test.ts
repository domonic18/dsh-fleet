import { execFileSync } from "node:child_process";
import { mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { createGitStatus, defaultGitSpawn, parseStatusZ, statusCode } from "./git-status.js";
import type { GitProcess, GitSpawnFn } from "./git-status.js";

const cleanups: (() => void)[] = [];

afterEach(() => {
  for (const cleanup of cleanups.splice(0)) cleanup();
});

class Emitter {
  private listeners: ((chunk: Buffer) => void)[] = [];

  on(_event: string, listener: (chunk: Buffer) => void): void {
    this.listeners.push(listener);
  }

  emit(data: string): void {
    for (const listener of this.listeners) listener(Buffer.from(data, "utf8"));
  }
}

class FakeChild implements GitProcess {
  stdout = new Emitter();
  stderr = new Emitter();
  kills: string[] = [];
  private closed = false;
  private closeListeners: ((code: number | null) => void)[] = [];
  private errorListeners: ((error: Error) => void)[] = [];

  on(event: string, listener: ((code: number | null) => void) | ((error: Error) => void)): void {
    if (event === "error") this.errorListeners.push(listener as (error: Error) => void);
    else this.closeListeners.push(listener as (code: number | null) => void);
  }

  // 模拟被信号终止：同步触发 close，与真实进程行为一致
  kill(signal?: NodeJS.Signals): boolean {
    this.kills.push(signal ?? "SIGTERM");
    this.close(null);
    return true;
  }

  close(code: number | null): void {
    if (this.closed) return;
    this.closed = true;
    for (const listener of this.closeListeners) listener(code);
  }

  error(error: Error): void {
    for (const listener of this.errorListeners) listener(error);
  }
}

interface Step {
  args: string[];
  stdout?: string;
  stderr?: string;
  code?: number | null;
  hang?: boolean;
  error?: Error;
}

// 按调用顺序回放脚本，并记录每次 spawn 的 args/cwd
function scripted(steps: Step[]): { spawn: GitSpawnFn; calls: { args: string[]; cwd: string }[] } {
  const calls: { args: string[]; cwd: string }[] = [];
  const children: FakeChild[] = [];
  const spawn: GitSpawnFn = (args, cwd) => {
    calls.push({ args, cwd });
    const step = steps[calls.length - 1];
    const child = new FakeChild();
    children.push(child);
    setImmediate(() => {
      if (step === undefined) throw new Error("spawn 调用超出脚本");
      if (step.error !== undefined) {
        child.error(step.error);
        return;
      }
      if (step.stdout !== undefined) child.stdout.emit(step.stdout);
      if (step.stderr !== undefined) child.stderr.emit(step.stderr);
      if (!step.hang) child.close(step.code ?? 0);
    });
    return child;
  };
  return { spawn, calls };
}

const hasGit = (() => {
  try {
    execFileSync("git", ["--version"], { stdio: "ignore" });
    return true;
  } catch {
    return false;
  }
})();

const gitPath = hasGit ? "git" : undefined;

describe("statusCode / parseStatusZ", () => {
  it("XY 合成单字母：冲突 > 重命名 > 删除 > 新增 > 修改，忽略 !", () => {
    expect(statusCode("M", " ")).toBe("M");
    expect(statusCode("M", "M")).toBe("M");
    expect(statusCode("A", "M")).toBe("A");
    expect(statusCode("D", " ")).toBe("D");
    expect(statusCode("R", "M")).toBe("R");
    expect(statusCode("C", " ")).toBe("R");
    expect(statusCode("?", "?")).toBe("?");
    expect(statusCode("U", "U")).toBe("U");
    expect(statusCode("A", "A")).toBe("U");
    expect(statusCode("D", "D")).toBe("U");
    expect(statusCode("!", "!")).toBeUndefined();
  });

  it("-z 解析：重命名带原路径 token，未跟踪、冲突、删除各归其位", () => {
    const entries = parseStatusZ("M  src/a.txt\0RM src/new.txt\0src/old.txt\0?? new.txt\0UU conf.txt\0 D gone.txt\0");
    expect(entries).toEqual([
      { path: "src/a.txt", code: "M" },
      { path: "src/new.txt", code: "R", from: "src/old.txt" },
      { path: "new.txt", code: "?" },
      { path: "conf.txt", code: "U" },
      { path: "gone.txt", code: "D" },
    ]);
    expect(parseStatusZ("")).toEqual([]);
  });
});

describe("createGitStatus", () => {
  it("PATH 上没有 git：直接不可用，不 spawn", async () => {
    const { spawn, calls } = scripted([]);
    const status = createGitStatus({ commandPath: () => undefined, spawn });
    expect(await status("/tmp")).toEqual({ kind: "unavailable", reason: "git-unavailable" });
    expect(calls).toEqual([]);
  });

  it("非仓库目录（rev-parse 退出 128）→ not-repository，不再跑 status", async () => {
    const { spawn, calls } = scripted([{ args: [], code: 128, stderr: "fatal: not a git repository\n" }]);
    const status = createGitStatus({ commandPath: (c) => (c === "git" ? "/usr/bin/git" : undefined), spawn });
    const result = await status("/tmp/somewhere");
    expect(result).toEqual({ kind: "unavailable", reason: "not-repository", detail: "fatal: not a git repository" });
    expect(calls.map((call) => call.args)).toEqual([["rev-parse", "--show-toplevel"]]);
    expect(calls[0]?.cwd).toBe("/tmp/somewhere");
  });

  it("仓库目录：先取根目录再取 status，条目按 -z 解析", async () => {
    const { spawn, calls } = scripted([
      { args: [], stdout: "/repo\n" },
      { args: [], stdout: " M a.txt\0?? b.txt\0" },
    ]);
    const status = createGitStatus({ commandPath: (c) => (c === "git" ? "/usr/bin/git" : undefined), spawn });
    const result = await status("/repo/sub");
    expect(result).toEqual({ kind: "repository", root: "/repo", entries: [{ path: "a.txt", code: "M" }, { path: "b.txt", code: "?" }], truncated: false });
    expect(calls[1]?.args).toEqual(["status", "--porcelain=v1", "-z", "--untracked-files=all"]);
    expect(calls[1]?.cwd).toBe("/repo/sub");
  });

  it("status 超时 → 杀进程并报 timeout；输出超上限 → too-large", async () => {
    const { spawn, calls } = scripted([{ args: [], stdout: "/repo\n" }, { args: [], hang: true }]);
    const status = createGitStatus({ commandPath: (c) => (c === "git" ? "/usr/bin/git" : undefined), spawn, timeoutMs: 20 });
    expect(await status("/repo")).toEqual({ kind: "unavailable", reason: "timeout" });
    expect(calls).toHaveLength(2);

    const big = scripted([{ args: [], stdout: "/repo\n" }, { args: [], stdout: "x".repeat(4 * 1024 * 1024 + 1) }]);
    const bigStatus = createGitStatus({ commandPath: (c) => (c === "git" ? "/usr/bin/git" : undefined), spawn: big.spawn });
    expect(await bigStatus("/repo")).toEqual({ kind: "unavailable", reason: "too-large" });
  });

  it("spawn 报错 / status 非零退出 → failed 带原因；条目超 2 万截断", async () => {
    const failing = scripted([{ args: [], error: new Error("spawn git ENOENT") }]);
    const status = createGitStatus({ commandPath: (c) => (c === "git" ? "/usr/bin/git" : undefined), spawn: failing.spawn });
    expect(await status("/repo")).toEqual({ kind: "unavailable", reason: "failed", detail: "spawn git ENOENT" });

    const broken = scripted([{ args: [], stdout: "/repo\n" }, { args: [], code: 1, stderr: "fatal: bad index\n" }]);
    const brokenStatus = createGitStatus({ commandPath: (c) => (c === "git" ? "/usr/bin/git" : undefined), spawn: broken.spawn });
    expect(await brokenStatus("/repo")).toEqual({ kind: "unavailable", reason: "failed", detail: "fatal: bad index" });

    const many = Array.from({ length: 20_005 }, (_, i) => `?? f${String(i)}\0`).join("");
    const huge = scripted([{ args: [], stdout: "/repo\n" }, { args: [], stdout: many }]);
    const hugeStatus = createGitStatus({ commandPath: (c) => (c === "git" ? "/usr/bin/git" : undefined), spawn: huge.spawn });
    const hugeResult = await hugeStatus("/repo");
    expect(hugeResult.kind).toBe("repository");
    if (hugeResult.kind !== "repository") return;
    expect(hugeResult.entries).toHaveLength(20_000);
    expect(hugeResult.truncated).toBe(true);
  });

  it.skipIf(!hasGit)("真实 git：修改 + 未跟踪识别，根目录为 realpath", async () => {
    const dir = mkdtempSync(join(tmpdir(), "fleet-git-"));
    cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
    const git = (...args: string[]): void => {
      execFileSync("git", args, { cwd: dir, stdio: "ignore" });
    };
    git("init", "-q");
    writeFileSync(join(dir, "a.txt"), "one\n");
    git("add", "a.txt");
    git("-c", "user.email=t@t", "-c", "user.name=t", "commit", "-qm", "init");
    writeFileSync(join(dir, "a.txt"), "two\n");
    writeFileSync(join(dir, "new.txt"), "n\n");
    const status = createGitStatus({ commandPath: (c) => (c === "git" ? gitPath : undefined), spawn: defaultGitSpawn });
    const result = await status(dir);
    expect(result).toEqual({
      kind: "repository",
      root: realpathSync(dir),
      entries: [
        { path: "a.txt", code: "M" },
        { path: "new.txt", code: "?" },
      ],
      truncated: false,
    });
  });
});
