import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { cleanDiagnostic, failureCodeOf, isDownloadFailure, isScriptFailure } from "./install-diagnostics.js";
import { binaryCandidates, createInstaller, isInstallable } from "./install.js";
import type { Installer } from "./install.js";
import { setupFakeNpm } from "./install-fixture.js";
import type { FakeNpm, FakeNpmMode } from "./install-fixture.js";
import { createAgentsService } from "./service.js";
import type { AgentsService } from "./service.js";
import { executableFile } from "./fs-list.js";
import type { AgentKind } from "./types.js";

const MIRROR = "https://registry.npmmirror.com";
const roots: string[] = [];
const disposables: { dispose(): void }[] = [];

afterEach(() => {
  for (const item of disposables.splice(0)) item.dispose();
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

function tempRoot(): string {
  const root = mkdtempSync(join(tmpdir(), "fleet-install-"));
  roots.push(root);
  return root;
}

async function settle(running: () => boolean, timeoutMs = 15_000): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (running()) {
    if (Date.now() > deadline) throw new Error("安装任务未在限时内结束");
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

function fakeEnv(npm: FakeNpm, path = `${npm.binDir}:/usr/bin:/bin`): NodeJS.ProcessEnv {
  return { PATH: path, HOME: process.env.HOME ?? "", ...npm.env };
}

interface Harness {
  installer: Installer;
  npm: FakeNpm;
  dataDir: string;
  installed: { agentId: string; binaryPath: string }[];
}

function setup(mode: FakeNpmMode, options: { agentId?: string; kind?: AgentKind; killGraceMs?: number; deadlineMs?: number; npmVars?: Record<string, string>; path?: string } = {}): Harness {
  const root = tempRoot();
  const dataDir = join(root, "data");
  const agentId = options.agentId ?? "claude-code";
  const kind: AgentKind = options.kind ?? (agentId === "codex" ? "codex" : "claude-code");
  const installed: Harness["installed"] = [];
  const npm = setupFakeNpm(root, mode, binaryCandidates(kind), options.npmVars);
  const installer = createInstaller({
    dataDir,
    env: fakeEnv(npm, options.path),
    onInstalled: async (id, binaryPath) => {
      installed.push({ agentId: id, binaryPath });
    },
    ...(options.killGraceMs === undefined ? {} : { killGraceMs: options.killGraceMs }),
    ...(options.deadlineMs === undefined ? {} : { deadlineMs: options.deadlineMs }),
    npmFallbacks: [],
  });
  disposables.push(installer);
  return { installer, npm, dataDir, installed };
}

function isDead(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return false;
  } catch {
    return true;
  }
}

async function waitForPid(npm: FakeNpm): Promise<number> {
  const deadline = Date.now() + 10_000;
  for (;;) {
    const pid = npm.childPid();
    if (pid !== undefined) return pid;
    if (Date.now() > deadline) throw new Error("假 npm 未写出孙进程 pid");
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

describe("specs", () => {
  it("maps kinds to pinned packages and platform binaries; unsupported platforms are not installable", () => {
    expect(binaryCandidates("claude-code", "darwin", "arm64")).toEqual([join("node_modules", "@anthropic-ai/claude-agent-sdk-darwin-arm64", "claude")]);
    expect(binaryCandidates("claude-code", "linux", "x64")).toEqual([
      join("node_modules", "@anthropic-ai/claude-agent-sdk-linux-x64", "claude"),
      join("node_modules", "@anthropic-ai/claude-agent-sdk-linux-x64-musl", "claude"),
    ]);
    expect(binaryCandidates("codex", "darwin", "arm64")).toEqual([join("node_modules", "@openai/codex-darwin-arm64", "vendor", "aarch64-apple-darwin", "bin", "codex")]);
    expect(binaryCandidates("codex", "win32", "x64")).toEqual([join("node_modules", "@openai/codex-win32-x64", "vendor", "x86_64-pc-windows-msvc", "bin", "codex.exe")]);
    expect(binaryCandidates("codex", "sunos", "x64")).toEqual([]);
    expect(binaryCandidates("acp")).toEqual([]);
    expect(isInstallable("claude-code")).toBe(true);
    expect(isInstallable("workbuddy")).toBe(false);
  });
});

describe("diagnostics", () => {
  it("scrubs credentials and folds urls to origin, strips ansi, caps length", () => {
    const line = cleanDiagnostic(
      "\x1b[31mnpm ERR!\x1b[0m token npm_abcdefghijklmnopqrstuvwxyz Authorization: Bearer abc.def.ghi sk-ant-api03-abcdefghijklmnop api_key=AKIA1234 https://registry.npmjs.org/@anthropic-ai%2fsdk?token=zzz",
    );
    expect(line).not.toContain("\x1b");
    expect(line).not.toContain("npm_abcdef");
    expect(line).not.toContain("abc.def.ghi");
    expect(line).not.toContain("sk-ant-api03-abc");
    expect(line).not.toContain("AKIA1234");
    expect(line).not.toContain("token=zzz");
    expect(line).toContain("https://registry.npmjs.org");
    expect(line).toContain("[redacted]");
    expect(cleanDiagnostic("x".repeat(1000))).toHaveLength(400);
    expect(cleanDiagnostic("see (https://example.com/a)")).toBe("see (https://example.com)");
  });

  it("classifies failure codes, script failures and download failures", () => {
    expect(failureCodeOf("npm ERR! code E404")).toBe("E404");
    expect(failureCodeOf("npm error code ENOTFOUND")).toBe("ENOTFOUND");
    expect(failureCodeOf("npm ERR! 404 Not Found")).toBeUndefined();
    expect(isScriptFailure("npm ERR! command sh -c node postinstall.js failed")).toBe(true);
    expect(isScriptFailure("npm ERR! code ELIFECYCLE")).toBe(true);
    expect(isScriptFailure("npm ERR! code E404")).toBe(false);
    expect(isDownloadFailure("ENOTFOUND")).toBe(true);
    expect(isDownloadFailure("E503")).toBe(true);
    expect(isDownloadFailure("E404")).toBe(false);
    expect(isDownloadFailure(undefined)).toBe(false);
  });
});

describe("installer", () => {
  it("installs a pinned package into the fleet dir and hands the verified binary to onInstalled", async () => {
    const h = setup("ok");
    expect(h.installer.start("claude-code", "claude-code")).toEqual({ ok: true });
    await settle(() => h.installer.status("claude-code").running);
    const status = h.installer.status("claude-code");
    expect(status.result).toEqual({ ok: true });
    expect(status.stage).toBe("complete");
    expect(status.lines.at(-1)).toBe("安装完成");
    expect(status.lines[0]).toBe("npm install @anthropic-ai/claude-agent-sdk@0.3.358");
    const binaryPath = join(h.dataDir, "install", "claude-code", binaryCandidates("claude-code")[0] ?? "x");
    expect(h.installed).toEqual([{ agentId: "claude-code", binaryPath }]);
    expect(executableFile(binaryPath)).toBe(true);
    expect(JSON.parse(readFileSync(join(h.dataDir, "install", "claude-code", "package.json"), "utf8"))).toMatchObject({ private: true });
    const [call] = h.npm.invocations();
    expect(call?.args).toEqual([
      "install",
      "--prefix",
      join(h.dataDir, "install", "claude-code"),
      "--no-audit",
      "--no-fund",
      "--omit=dev",
      "--save-exact",
      "@anthropic-ai/claude-agent-sdk@0.3.358",
    ]);
  });

  it("installs codex through the same channel and points at the vendored platform binary", async () => {
    const h = setup("ok", { agentId: "codex" });
    expect(h.installer.start("codex", "codex")).toEqual({ ok: true });
    await settle(() => h.installer.status("codex").running);
    expect(h.installer.status("codex").result).toEqual({ ok: true });
    expect(h.installed[0]?.binaryPath).toBe(join(h.dataDir, "install", "codex", binaryCandidates("codex")[0] ?? "x"));
    expect(h.npm.invocations()[0]?.args.at(-1)).toBe("@openai/codex@0.180.0");
  });

  it("retries once with npmmirror when npmjs fails at the network layer and the registry is default", async () => {
    const h = setup("netfail");
    h.installer.start("claude-code", "claude-code");
    await settle(() => h.installer.status("claude-code").running);
    const status = h.installer.status("claude-code");
    expect(status.result).toEqual({ ok: true });
    const calls = h.npm.invocations().map((call) => call.args);
    expect(calls).toHaveLength(4);
    expect(calls[0]?.at(-1)).toBe("@anthropic-ai/claude-agent-sdk@0.3.358");
    expect(calls[1]).toEqual(["config", "get", "@anthropic-ai:registry"]);
    expect(calls[2]).toEqual(["config", "get", "registry"]);
    expect(calls[3]?.at(-1)).toBe(`--registry=${MIRROR}`);
    expect(status.lines).toContain(`npmjs 访问失败，改用镜像 ${MIRROR} 重试`);
    expect(status.lines.join("\n")).not.toContain("\x1b");
    expect(status.lines.join("\n")).toContain("https://registry.npmjs.org ");
    expect(status.lines.join("\n")).not.toContain("registry.npmjs.org/@anthropic-ai");
  });

  it("does not retry on non-network failures, script failures, or when a custom registry is configured", async () => {
    const e404 = setup("fail");
    e404.installer.start("claude-code", "claude-code");
    await settle(() => e404.installer.status("claude-code").running);
    expect(e404.installer.status("claude-code").result).toEqual({ ok: false, error: "npm 安装失败（E404）" });
    expect(e404.npm.invocations()).toHaveLength(1);

    const script = setup("scriptnet");
    script.installer.start("claude-code", "claude-code");
    await settle(() => script.installer.status("claude-code").running);
    expect(script.installer.status("claude-code").result).toEqual({ ok: false, error: "npm 安装失败（ECONNRESET）" });
    expect(script.npm.invocations()).toHaveLength(1);

    const scoped = setup("netfail", { npmVars: { FAKE_NPM_SCOPED: "https://npm.corp.example/" } });
    scoped.installer.start("claude-code", "claude-code");
    await settle(() => scoped.installer.status("claude-code").running);
    expect(scoped.installer.status("claude-code").result?.ok).toBe(false);
    expect(scoped.npm.invocations().map((call) => call.args[0])).toEqual(["install", "config"]);

    const custom = setup("netfail", { npmVars: { FAKE_NPM_REGISTRY: `${MIRROR}/` } });
    custom.installer.start("claude-code", "claude-code");
    await settle(() => custom.installer.status("claude-code").running);
    expect(custom.installer.status("claude-code").result?.ok).toBe(false);
    expect(custom.npm.invocations().map((call) => call.args[0])).toEqual(["install", "config", "config"]);
  });

  it("never surfaces credentials from npm output", async () => {
    const h = setup("leak");
    h.installer.start("claude-code", "claude-code");
    await settle(() => h.installer.status("claude-code").running);
    const text = h.installer.status("claude-code").lines.join("\n");
    expect(text).not.toContain("npm_abcdef");
    expect(text).not.toContain("abc.def.ghi");
    expect(text).not.toContain("sk-ant-api03-abc");
    expect(text).not.toContain("AKIA1234");
    expect(text).toContain("[redacted]");
  });

  it("fails fast with a hint when npm is missing", async () => {
    const h = setup("ok", { path: "/nonexistent" });
    h.installer.start("claude-code", "claude-code");
    await settle(() => h.installer.status("claude-code").running);
    expect(h.installer.status("claude-code").result).toEqual({ ok: false, error: "未找到 npm：请先安装 Node.js（https://nodejs.org）再重试" });
    expect(h.npm.invocations()).toHaveLength(0);
  });

  it("rejects kinds without an install path", () => {
    const h = setup("ok");
    expect(h.installer.start("acp-gemini", "acp")).toEqual({ ok: false, error: "该 Agent 不支持在此主机一键安装" });
    expect(h.installer.start("nope", "workbuddy")).toEqual({ ok: false, error: "该 Agent 不支持在此主机一键安装" });
    expect(h.installer.status("nope")).toEqual({ agentId: "nope", running: false, stage: "idle", lines: [] });
  });

  it("serves a custom entry through its kind spec while keeping the install dir per agent id", async () => {
    const h = setup("ok", { agentId: "my-claude", kind: "claude-code" });
    expect(h.installer.start("my-claude", "claude-code")).toEqual({ ok: true });
    await settle(() => h.installer.status("my-claude").running);
    expect(h.installer.status("my-claude").result).toEqual({ ok: true });
    const binaryPath = join(h.dataDir, "install", "my-claude", binaryCandidates("claude-code")[0] ?? "x");
    expect(h.installed).toEqual([{ agentId: "my-claude", binaryPath }]);
  });

  it("single-flights a running job and kills the whole process group on dispose", async () => {
    const h = setup("hang", { killGraceMs: 200 });
    expect(h.installer.start("claude-code", "claude-code")).toEqual({ ok: true });
    expect(h.installer.start("claude-code", "claude-code")).toEqual({ ok: true });
    expect(h.installer.status("claude-code").running).toBe(true);
    const pid = await waitForPid(h.npm);
    h.installer.dispose();
    await settle(() => h.installer.status("claude-code").running);
    expect(h.installer.status("claude-code").result).toEqual({ ok: false, error: "服务停止，安装中止" });
    expect(h.npm.invocations()).toHaveLength(1);
    expect(h.installed).toEqual([]);
    const deadline = Date.now() + 5000;
    while (!isDead(pid) && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 20));
    expect(isDead(pid)).toBe(true);
  });

  it("enforces the shared deadline", async () => {
    const h = setup("hang", { killGraceMs: 100, deadlineMs: 150 });
    h.installer.start("claude-code", "claude-code");
    await settle(() => h.installer.status("claude-code").running);
    expect(h.installer.status("claude-code").result).toEqual({ ok: false, error: "安装超时" });
  });

  it("restarts after a failed attempt", async () => {
    const h = setup("fail");
    h.installer.start("claude-code", "claude-code");
    await settle(() => h.installer.status("claude-code").running);
    expect(h.installer.start("claude-code", "claude-code")).toEqual({ ok: true });
    await settle(() => h.installer.status("claude-code").running);
    expect(h.npm.invocations()).toHaveLength(2);
  });
});

describe("agents service wiring", () => {
  it("writes a user-table override pointing at the installed binary so the catalog flips to available", async () => {
    const root = tempRoot();
    const npm = setupFakeNpm(root, "ok", binaryCandidates("claude-code"));
    const service: AgentsService = createAgentsService({ dataDir: join(root, "data"), env: fakeEnv(npm), warn: () => {} });
    disposables.push(service);
    expect(service.startInstall("nope")).toEqual({ ok: false, error: "Agent 不存在", notFound: true });
    expect(service.startInstall("acp-gemini")).toEqual({ ok: false, error: "该 Agent 不支持在此主机一键安装" });
    expect((await service.catalog()).find((item) => item.id === "claude-code")).toMatchObject({ available: false, installable: true });
    expect(service.startInstall("claude-code")).toEqual({ ok: true });
    await settle(() => service.installStatus("claude-code").running);
    expect(service.installStatus("claude-code").result).toEqual({ ok: true });
    const binaryPath = join(root, "data", "install", "claude-code", binaryCandidates("claude-code")[0] ?? "x");
    expect(service.entries().find((entry) => entry.id === "claude-code")).toMatchObject({ command: binaryPath, kind: "claude-code", preset: false });
    expect(service.userIds()).toContain("claude-code");
    expect((await service.catalog()).find((item) => item.id === "claude-code")).toMatchObject({ available: true, version: "2.1.0", path: binaryPath, source: "npm" });
    expect(existsSync(join(root, "data", "agents", "claude-code.json"))).toBe(true);
  });
});
