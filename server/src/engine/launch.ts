import { spawn } from "node:child_process";
import { DSH_COMMAND } from "./home.js";
import type { EngineHome } from "./home.js";

const TOKEN_URL = /http:\/\/127\.0\.0\.1:\d+\/\?token=[A-Za-z0-9_-]+/;
const BOOT_TIMEOUT_MS = 60_000;
const TERM_GRACE_MS = 5_000;

export interface LaunchedEngine {
  child: EngineProcess;
  port: number;
  token: string;
}

interface EngineOutput {
  on(event: "data", listener: (chunk: Buffer) => void): unknown;
  off(event: "data", listener: (chunk: Buffer) => void): unknown;
  resume(): unknown;
}

// 引擎进程只用到这几面：单测用假进程顶替
export interface EngineProcess {
  readonly stdout: EngineOutput | null;
  readonly stderr: EngineOutput | null;
  readonly exitCode: number | null;
  readonly signalCode: NodeJS.Signals | null;
  once(event: "exit", listener: (code: number | null, signal: NodeJS.Signals | null) => void): unknown;
  once(event: "error", listener: (error: Error) => void): unknown;
  kill(signal?: NodeJS.Signals): unknown;
}

export type SpawnEngine = (command: string, args: string[], options: { cwd: string; env: NodeJS.ProcessEnv }) => EngineProcess;

export const spawnLocalEngine: SpawnEngine = (command, args, options) =>
  spawn(command, args, { ...options, stdio: ["ignore", "pipe", "pipe"] });

const exited = (child: EngineProcess): boolean => child.exitCode !== null || child.signalCode !== null;

export function launchEngine(home: EngineHome, spawnEngine: SpawnEngine = spawnLocalEngine): Promise<LaunchedEngine> {
  return new Promise((resolve, reject) => {
    const child = spawnEngine(
      DSH_COMMAND,
      ["--profile", home.profile, "--no-open", "--host", "127.0.0.1", "--port", "0"],
      { cwd: home.dir, env: home.engineEnv() },
    );
    let settled = false;
    let buffer = "";
    const boot: { timer?: NodeJS.Timeout } = {};
    const settle = (finish: () => void): void => {
      if (settled) return;
      settled = true;
      clearTimeout(boot.timer);
      child.stdout?.off("data", collect);
      child.stderr?.off("data", collect);
      finish();
    };
    // token URL 之后的输出不再攒着：引擎日志随进程寿命增长，而且管道没人读会写满、把引擎写阻塞卡死
    const collect = (chunk: Buffer): void => {
      buffer += chunk.toString("utf8");
      const matched = TOKEN_URL.exec(buffer);
      if (matched === null) return;
      const url = new URL(matched[0]);
      settle(() => {
        child.stdout?.resume();
        child.stderr?.resume();
        resolve({ child, port: Number(url.port), token: url.searchParams.get("token") ?? "" });
      });
    };
    // 超时的子进程必须自己收掉：只 reject 的话它成了孤儿，还占着 DSH_HOME
    boot.timer = setTimeout(() => {
      settle(() => {
        child.kill("SIGKILL");
        reject(new Error(`引擎 ${String(BOOT_TIMEOUT_MS)}ms 内未打印 token URL`));
      });
    }, BOOT_TIMEOUT_MS);
    child.stdout?.on("data", collect);
    child.stderr?.on("data", collect);
    child.once("error", (error) => {
      settle(() => reject(error));
    });
    child.once("exit", (code) => {
      settle(() => reject(new Error(`引擎提前退出（code ${code}）`)));
    });
  });
}

export function stopEngine(child: EngineProcess): Promise<void> {
  return new Promise((resolve, reject) => {
    if (exited(child)) {
      resolve();
      return;
    }
    const timer = setTimeout(() => {
      child.kill("SIGKILL");
      reject(new Error("引擎未在宽限期内退出，已 SIGKILL"));
    }, TERM_GRACE_MS);
    child.once("exit", () => {
      clearTimeout(timer);
      resolve();
    });
    child.kill("SIGTERM");
  });
}
