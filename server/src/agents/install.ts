import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { executableFile } from "./fs-list.js";
import { isDownloadFailure } from "./install-diagnostics.js";
import { INSTALL_TAIL_LINES } from "./limits.js";
import { findNpm, runNpm, type NpmRunResult } from "./npm-run.js";
import type { AgentKind, AgentResult, Result } from "./types.js";

// 对齐 dsh-Go：一键安装只有「钉版本 npm 包」一种形态，从不跑 curl|bash，所以无需确认弹窗；
// 装进 fleet 自有目录并直指平台子包里的完整二进制，不依赖 PATH 上有 node
const MIRROR = "https://registry.npmmirror.com";
const NPMJS = "https://registry.npmjs.org";
const DEADLINE_MS = 10 * 60 * 1000;
const CONFIG_TIMEOUT_MS = 15_000;
const SUPPORTED_PLATFORMS = new Set(["darwin-x64", "darwin-arm64", "linux-x64", "linux-arm64", "win32-x64", "win32-arm64"]);

const CODEX_TRIPLES: Record<string, string> = {
  "darwin-arm64": "aarch64-apple-darwin",
  "darwin-x64": "x86_64-apple-darwin",
  "linux-x64": "x86_64-unknown-linux-musl",
  "linux-arm64": "aarch64-unknown-linux-musl",
  "win32-x64": "x86_64-pc-windows-msvc",
  "win32-arm64": "aarch64-pc-windows-msvc",
};

export interface InstallSpec {
  package: string;
  version: string;
  binary(platform: string, arch: string): string[];
}

// 规格按 kind 键（同 kind 的自定义条目复用同一安装通道），装进的目录仍按 agentId 隔离
export const INSTALL_SPECS: Partial<Record<AgentKind, InstallSpec>> = {
  "claude-code": {
    package: "@anthropic-ai/claude-agent-sdk",
    version: "0.3.358",
    binary: (platform, arch) => {
      const exe = platform === "win32" ? "claude.exe" : "claude";
      const variants = platform === "linux" ? ["", "-musl"] : [""];
      return variants.map((variant) => join("node_modules", `@anthropic-ai/claude-agent-sdk-${platform}-${arch}${variant}`, exe));
    },
  },
  codex: {
    package: "@openai/codex",
    version: "0.180.0",
    binary: (platform, arch) => {
      const triple = CODEX_TRIPLES[`${platform}-${arch}`];
      if (triple === undefined) return [];
      const exe = platform === "win32" ? "codex.exe" : "codex";
      return [join("node_modules", `@openai/codex-${platform}-${arch}`, "vendor", triple, "bin", exe)];
    },
  },
};

export function installSpecOf(kind: AgentKind): InstallSpec | undefined {
  return INSTALL_SPECS[kind];
}

// 安装目录内二进制的候选相对路径（glibc 在前、musl 在后）；平台不受支持返回空 = 不可装
export function binaryCandidates(kind: AgentKind, platform = process.platform, arch = process.arch): string[] {
  const spec = installSpecOf(kind);
  if (spec === undefined || !SUPPORTED_PLATFORMS.has(`${platform}-${arch}`)) return [];
  return spec.binary(platform, arch);
}

export function isInstallable(kind: AgentKind): boolean {
  return binaryCandidates(kind).length > 0;
}

export type InstallStage = "idle" | "starting" | "output" | "retrying" | "complete" | "failed";

export type InstallResult = Result;

export interface InstallStatus {
  agentId: string;
  running: boolean;
  stage: InstallStage;
  lines: string[];
  result?: InstallResult;
}

interface Job {
  controller: AbortController;
  stage: InstallStage;
  lines: string[];
  result?: InstallResult;
}

export interface InstallerDeps {
  dataDir: string;
  env?: NodeJS.ProcessEnv;
  onInstalled(agentId: string, binaryPath: string): Promise<void>;
  deadlineMs?: number;
  killGraceMs?: number;
  npmFallbacks?: string[];
}

export interface Installer {
  start(agentId: string, kind: AgentKind): AgentResult;
  status(agentId: string): InstallStatus;
  dispose(): void;
}

function abortReason(signal: AbortSignal): string {
  return signal.reason instanceof Error ? signal.reason.message : "安装已中止";
}

function needsMirror(outcome: NpmRunResult): boolean {
  return outcome.code !== 0 && !outcome.scriptFailure && isDownloadFailure(outcome.failureCode);
}

// 显式配置了 scope 私有源或非 npmjs 源时尊重用户配置，不换镜像
async function canUseMirror(
  npmPath: string,
  pkg: string,
  options: { env: NodeJS.ProcessEnv; signal: AbortSignal; killGraceMs?: number },
): Promise<boolean> {
  const scope = pkg.startsWith("@") ? pkg.slice(0, pkg.indexOf("/")) : undefined;
  const runOptions = { ...options, timeoutMs: CONFIG_TIMEOUT_MS };
  if (scope !== undefined) {
    const scoped = await runNpm(npmPath, ["config", "get", `${scope}:registry`], runOptions);
    if (scoped.aborted || scoped.code !== 0) return false;
    const value = scoped.stdout.trim();
    if (value.length > 0 && value !== "undefined") return false;
  }
  const registry = await runNpm(npmPath, ["config", "get", "registry"], runOptions);
  if (registry.aborted || registry.code !== 0) return false;
  return registry.stdout.trim().replace(/\/+$/, "") === NPMJS;
}

export function createInstaller(deps: InstallerDeps): Installer {
  const env = deps.env ?? process.env;
  const jobs = new Map<string, Job>();
  const push = (job: Job, stage: InstallStage, line: string): void => {
    job.stage = stage;
    job.lines.push(line);
    if (job.lines.length > INSTALL_TAIL_LINES) job.lines.shift();
  };

  async function run(agentId: string, spec: InstallSpec, candidates: readonly string[], job: Job): Promise<void> {
    const { signal } = job.controller;
    const fail = (error: string): void => {
      push(job, "failed", error);
      job.result = { ok: false, error };
    };
    const runOptions = {
      env,
      signal,
      onLine: (line: string) => push(job, "output", line),
      ...(deps.killGraceMs === undefined ? {} : { killGraceMs: deps.killGraceMs }),
    };
    try {
      const dir = join(deps.dataDir, "install", agentId);
      mkdirSync(dir, { recursive: true });
      const manifest = join(dir, "package.json");
      if (!existsSync(manifest)) {
        writeFileSync(manifest, `${JSON.stringify({ name: "dsh-fleet-agent-install", private: true }, undefined, 2)}\n`);
      }
      push(job, "starting", `npm install ${spec.package}@${spec.version}`);
      const npmPath = findNpm(env, deps.npmFallbacks);
      if (npmPath === undefined) return fail("未找到 npm：请先安装 Node.js（https://nodejs.org）再重试");
      const args = ["install", "--prefix", dir, "--no-audit", "--no-fund", "--omit=dev", "--save-exact", `${spec.package}@${spec.version}`];
      let outcome = await runNpm(npmPath, args, runOptions);
      if (outcome.aborted) return fail(abortReason(signal));
      // 只有网络类失败且用户没自配源才换镜像；依赖缺失、鉴权失败、安装脚本失败重试无意义
      if (needsMirror(outcome) && (await canUseMirror(npmPath, spec.package, runOptions))) {
        if (signal.aborted) return fail(abortReason(signal));
        push(job, "retrying", `npmjs 访问失败，改用镜像 ${MIRROR} 重试`);
        outcome = await runNpm(npmPath, [...args, `--registry=${MIRROR}`], runOptions);
        if (outcome.aborted) return fail(abortReason(signal));
      }
      if (outcome.code !== 0) {
        return fail(outcome.failureCode === undefined ? `npm 退出码 ${String(outcome.code)}` : `npm 安装失败（${outcome.failureCode}）`);
      }
      const binaryPath = candidates.map((relative) => join(dir, relative)).find(executableFile);
      if (binaryPath === undefined) return fail("npm 已正常退出，但未找到安装的可执行文件");
      await deps.onInstalled(agentId, binaryPath);
      push(job, "complete", "安装完成");
      job.result = { ok: true };
    } catch (error) {
      fail(error instanceof Error ? error.message : String(error));
    }
  }

  function start(agentId: string, kind: AgentKind): AgentResult {
    const spec = installSpecOf(kind);
    const candidates = binaryCandidates(kind);
    if (spec === undefined || candidates.length === 0) return { ok: false, error: "该 Agent 不支持在此主机一键安装" };
    const existing = jobs.get(agentId);
    if (existing !== undefined && existing.result === undefined) return { ok: true };
    const job: Job = { controller: new AbortController(), stage: "idle", lines: [] };
    const deadline = setTimeout(() => job.controller.abort(new Error("安装超时")), deps.deadlineMs ?? DEADLINE_MS);
    deadline.unref();
    void run(agentId, spec, candidates, job).finally(() => clearTimeout(deadline));
    jobs.set(agentId, job);
    return { ok: true };
  }

  function status(agentId: string): InstallStatus {
    const job = jobs.get(agentId);
    if (job === undefined) return { agentId, running: false, stage: "idle", lines: [] };
    return { agentId, running: job.result === undefined, stage: job.stage, lines: [...job.lines], ...(job.result === undefined ? {} : { result: job.result }) };
  }

  function dispose(): void {
    for (const job of jobs.values()) {
      if (job.result === undefined) job.controller.abort(new Error("服务停止，安装中止"));
    }
  }

  return { start, status, dispose };
}
