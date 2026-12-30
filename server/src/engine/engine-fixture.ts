import { EventEmitter } from "node:events";
import { mkdtempSync, mkdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { PassThrough } from "node:stream";
import type { EngineProcess, SpawnEngine } from "./launch.js";

const TOKEN_LINE = "dsh web listening on http://127.0.0.1:41234/?token=fake-token_1\n";

// 假引擎进程：不打印、不退出，一切由测试驱动（ready 打印 token URL、exit 退出、fail 模拟 spawn 失败）
export class FakeEngine implements EngineProcess {
  readonly stdout = new PassThrough();
  readonly stderr = new PassThrough();
  readonly kills: NodeJS.Signals[] = [];
  exitCode: number | null = null;
  signalCode: NodeJS.Signals | null = null;
  // 置真后收到 kill 不退出（模拟不响应 SIGTERM 的引擎），由测试决定何时退出
  resistsKill = false;

  readonly #events = new EventEmitter();

  ready(): void {
    this.stdout.write(TOKEN_LINE);
  }

  exit(code: number | null, signal: NodeJS.Signals | null = null): void {
    this.exitCode = code;
    this.signalCode = signal;
    this.#events.emit("exit", code, signal);
  }

  fail(message: string): void {
    this.#events.emit("error", new Error(message));
  }

  once(event: "exit", listener: (code: number | null, signal: NodeJS.Signals | null) => void): unknown;
  once(event: "error", listener: (error: Error) => void): unknown;
  once(event: string, listener: (...args: never[]) => void): unknown {
    this.#events.once(event, listener as (...args: unknown[]) => void);
    return this;
  }

  kill(signal?: NodeJS.Signals): boolean {
    const sent = signal ?? "SIGTERM";
    this.kills.push(sent);
    if (!this.resistsKill) this.exit(null, sent);
    return true;
  }
}

export function fakeEngines(): { spawn: SpawnEngine; spawned: FakeEngine[] } {
  const spawned: FakeEngine[] = [];
  const spawn: SpawnEngine = () => {
    const child = new FakeEngine();
    spawned.push(child);
    return child;
  };
  return { spawn, spawned };
}

// 预先建好 profile 目录：ensureProfile 见到目录就不会去跑真正的 dsh
export function engineHomeFixture(): { options: { dshHome: string }; cleanup(): void } {
  const dir = mkdtempSync(join(tmpdir(), "fleet-engine-"));
  mkdirSync(join(dir, "profiles", "fleet"), { recursive: true });
  return { options: { dshHome: dir }, cleanup: () => rmSync(dir, { recursive: true, force: true }) };
}
