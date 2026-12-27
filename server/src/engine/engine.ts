import type { ChildProcess } from "node:child_process";
import { EngineHome } from "./home.js";
import { launchEngine, stopEngine } from "./launch.js";

export type EngineState = "idle" | "starting" | "ready" | "stopping" | "stopped" | "error";

export interface RunningEngine {
  port: number;
  token: string;
}

export class Engine {
  readonly home: EngineHome;
  #state: EngineState = "idle";
  #child: ChildProcess | undefined;

  constructor(options: { dshHome?: string; profile?: string } = {}) {
    this.home = new EngineHome(options);
  }

  get state(): EngineState {
    return this.#state;
  }

  async start(): Promise<RunningEngine> {
    if (this.#state === "ready") throw new Error("引擎已在运行");
    this.#state = "starting";
    try {
      this.home.ensureProfile();
      const launched = await launchEngine(this.home);
      this.#child = launched.child;
      this.#state = "ready";
      launched.child.once("exit", () => {
        if (this.#state === "ready") this.#state = "error";
      });
      return { port: launched.port, token: launched.token };
    } catch (error) {
      this.#state = "error";
      throw error;
    }
  }

  async stop(): Promise<void> {
    if (this.#child === undefined || this.#state === "stopped") {
      this.#state = "stopped";
      return;
    }
    this.#state = "stopping";
    try {
      await stopEngine(this.#child);
      this.#state = "stopped";
    } catch (error) {
      this.#state = "error";
      throw error;
    }
  }
}
