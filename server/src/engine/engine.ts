import { EngineHome } from "./home.js";
import { launchEngine, spawnLocalEngine, stopEngine } from "./launch.js";
import type { EngineProcess, SpawnEngine } from "./launch.js";

export type EngineState = "idle" | "starting" | "ready" | "stopping" | "stopped" | "error";

export interface RunningEngine {
  port: number;
  token: string;
}

export interface EngineOptions {
  dshHome?: string;
  profile?: string;
}

export class Engine {
  readonly home: EngineHome;
  readonly #spawn: SpawnEngine;
  #state: EngineState = "idle";
  #child: EngineProcess | undefined;
  #starting: Promise<RunningEngine> | undefined;
  #stopping: Promise<void> | undefined;

  constructor(options: EngineOptions = {}, deps: { spawn?: SpawnEngine } = {}) {
    this.home = new EngineHome(options);
    this.#spawn = deps.spawn ?? spawnLocalEngine;
  }

  get state(): EngineState {
    return this.#state;
  }

  // 启动中再调拿到的是同一次启动（不会多拉一个引擎）；已就绪或正在停止时拒绝
  start(): Promise<RunningEngine> {
    if (this.#state === "ready") return Promise.reject(new Error("引擎已在运行"));
    if (this.#state === "stopping") return Promise.reject(new Error("引擎正在停止"));
    this.#starting ??= this.#launch();
    return this.#starting;
  }

  async #launch(): Promise<RunningEngine> {
    this.#state = "starting";
    try {
      this.home.ensureProfile();
      const launched = await launchEngine(this.home, this.#spawn);
      this.#child = launched.child;
      // 启动途中被叫停：状态留给 stop 去收，它接着就把这个刚出来的子进程停掉
      if (this.state !== "stopping") this.#state = "ready";
      launched.child.once("exit", () => {
        if (this.#state === "ready") this.#state = "error";
      });
      return { port: launched.port, token: launched.token };
    } catch (error) {
      if (this.state !== "stopping") this.#state = "error";
      throw error;
    } finally {
      this.#starting = undefined;
    }
  }

  // 正在停止时再调共享同一次；启动途中被叫停就等子进程出来再停，不留孤儿
  stop(): Promise<void> {
    if (this.#state === "stopping") return this.#stopping ?? Promise.resolve();
    if (this.#state === "stopped") return Promise.resolve();
    this.#stopping = this.#shutdown();
    return this.#stopping;
  }

  async #shutdown(): Promise<void> {
    this.#state = "stopping";
    const starting = this.#starting;
    if (starting !== undefined) await starting.catch(() => undefined);
    const child = this.#child;
    if (child === undefined) {
      this.#state = "stopped";
      return;
    }
    try {
      await stopEngine(child);
      this.#state = "stopped";
    } catch (error) {
      this.#state = "error";
      throw error;
    }
  }
}
