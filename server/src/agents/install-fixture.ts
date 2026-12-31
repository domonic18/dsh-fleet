import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

// 假 npm：真实 node 进程（shebang 指向当前 node），按 FAKE_NPM_MODE 模拟安装结果，调用记录落 FAKE_NPM_LOG
export type FakeNpmMode = "ok" | "netfail" | "fail" | "scriptfail" | "scriptnet" | "leak" | "hang";

const FAKE_NPM = String.raw`"use strict";
const { appendFileSync, mkdirSync, writeFileSync, chmodSync } = require("node:fs");
const { dirname, join } = require("node:path");
const { spawn } = require("node:child_process");
const args = process.argv.slice(2);
appendFileSync(process.env.FAKE_NPM_LOG, JSON.stringify({ args, cwd: process.cwd() }) + "\n");
if (args[0] === "config") {
  const key = args[2];
  const value = key === "registry" ? process.env.FAKE_NPM_REGISTRY ?? "https://registry.npmjs.org/" : process.env.FAKE_NPM_SCOPED ?? "undefined";
  process.stdout.write(value + "\n");
  process.exit(0);
}
const mode = process.env.FAKE_NPM_MODE;
const mirrored = args.some((arg) => arg.startsWith("--registry="));
if (mode === "netfail" && !mirrored) {
  process.stderr.write("\x1b[31mnpm ERR!\x1b[0m code ENOTFOUND\n");
  process.stderr.write("npm ERR! FetchError request to https://registry.npmjs.org/@anthropic-ai%2fclaude-agent-sdk failed, reason: getaddrinfo ENOTFOUND registry.npmjs.org\n");
  process.exit(1);
}
if (mode === "fail") {
  process.stderr.write("npm ERR! code E404\nnpm ERR! 404 Not Found\n");
  process.exit(1);
}
if (mode === "scriptfail") {
  process.stderr.write("npm ERR! code ELIFECYCLE\nnpm ERR! Failed at the pkg@1.0.0 install script\n");
  process.exit(1);
}
if (mode === "scriptnet") {
  process.stderr.write("npm ERR! code ECONNRESET\nnpm ERR! command sh -c node postinstall.js failed\n");
  process.exit(1);
}
if (mode === "leak") {
  process.stderr.write("npm ERR! token npm_abcdefghijklmnopqrstuvwxyz Authorization: Bearer abc.def.ghi sk-ant-api03-abcdefghijklmnop api_key=AKIA1234\nnpm ERR! code E401\n");
  process.exit(1);
}
if (mode === "hang") {
  process.on("SIGTERM", () => {});
  const child = spawn(process.execPath, ["-e", "process.on('SIGTERM', () => {}); setInterval(() => {}, 1000)"], { stdio: "ignore" });
  writeFileSync(process.env.FAKE_NPM_CHILD, String(child.pid));
  setInterval(() => {}, 1000);
  return;
}
const prefix = args[args.indexOf("--prefix") + 1];
for (const relative of JSON.parse(process.env.FAKE_NPM_BINARIES)) {
  const target = join(prefix, relative);
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, "#!/bin/sh\necho '2.1.0 (Claude Code)'\nexit 0\n");
  chmodSync(target, 0o755);
}
process.stdout.write("added 1 package in 1s\n");
process.exit(0);
`;

export interface FakeNpmInvocation {
  args: string[];
  cwd: string;
}

export interface FakeNpm {
  binDir: string;
  env: Record<string, string>;
  invocations(): FakeNpmInvocation[];
  childPid(): number | undefined;
}

export function setupFakeNpm(root: string, mode: FakeNpmMode, binaries: string[], vars: Record<string, string> = {}): FakeNpm {
  const binDir = join(root, "fake-bin");
  mkdirSync(binDir, { recursive: true });
  const script = join(binDir, "npm");
  writeFileSync(script, `#!${process.execPath}\n${FAKE_NPM}`);
  chmodSync(script, 0o755);
  const log = join(root, "npm-calls.jsonl");
  const childPidFile = join(root, "npm-child.pid");
  const env = {
    FAKE_NPM_MODE: mode,
    FAKE_NPM_LOG: log,
    FAKE_NPM_BINARIES: JSON.stringify(binaries),
    FAKE_NPM_CHILD: childPidFile,
    ...vars,
  };
  return {
    binDir,
    env,
    invocations: () => {
      if (!existsSync(log)) return [];
      return readFileSync(log, "utf8")
        .split("\n")
        .filter((line) => line.length > 0)
        .map((line) => JSON.parse(line) as FakeNpmInvocation);
    },
    childPid: () => {
      try {
        return Number(readFileSync(childPidFile, "utf8"));
      } catch {
        return undefined;
      }
    },
  };
}
