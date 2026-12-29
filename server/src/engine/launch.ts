import { spawn } from "node:child_process";
import type { ChildProcess } from "node:child_process";
import { DSH_COMMAND } from "./home.js";
import type { EngineHome } from "./home.js";

const TOKEN_URL = /http:\/\/127\.0\.0\.1:\d+\/\?token=[A-Za-z0-9_-]+/;
const BOOT_TIMEOUT_MS = 60_000;
const TERM_GRACE_MS = 5_000;

export interface LaunchedEngine {
  child: ChildProcess;
  port: number;
  token: string;
}

export function launchEngine(home: EngineHome): Promise<LaunchedEngine> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(
      () => reject(new Error(`引擎 ${BOOT_TIMEOUT_MS}ms 内未打印 token URL`)),
      BOOT_TIMEOUT_MS,
    );
    const child = spawn(DSH_COMMAND, ["--profile", home.profile, "--no-open", "--host", "127.0.0.1", "--port", "0"], {
      cwd: home.dir,
      env: home.engineEnv(),
      stdio: ["ignore", "pipe", "pipe"],
    });
    let buffer = "";
    const collect = (chunk: Buffer) => {
      buffer += chunk.toString("utf8");
      const matched = TOKEN_URL.exec(buffer);
      if (!matched) return;
      clearTimeout(timer);
      const url = new URL(matched[0]);
      resolve({ child, port: Number(url.port), token: url.searchParams.get("token") ?? "" });
    };
    child.stdout?.on("data", collect);
    child.stderr?.on("data", collect);
    child.on("error", (error) => {
      clearTimeout(timer);
      reject(error);
    });
    child.on("exit", (code) => {
      clearTimeout(timer);
      reject(new Error(`引擎提前退出（code ${code}）`));
    });
  });
}

export function stopEngine(child: ChildProcess): Promise<void> {
  return new Promise((resolve, reject) => {
    if (child.exitCode !== null) {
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
