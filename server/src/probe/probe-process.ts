import { spawn as nodeSpawn } from "node:child_process";
import { SHORT_KILL_GRACE_MS } from "../shared/process.js";

export interface ProbeProcess {
  stdin: { write(line: string): unknown; end(): void } | null;
  stdout: { setEncoding(encoding: string): unknown; on(event: "data", listener: (chunk: string) => void): unknown } | null;
  on(event: "error", listener: (error: Error) => void): unknown;
  on(event: "close", listener: () => void): unknown;
  kill(signal?: NodeJS.Signals): void;
  exitCode: number | null;
  signalCode: NodeJS.Signals | null;
}

export type SpawnFn = (command: string, args: string[]) => ProbeProcess;

export function defaultProbeSpawn(command: string, args: string[]): ProbeProcess {
  return nodeSpawn(command, args, { env: process.env, stdio: ["pipe", "pipe", "ignore"] }) as unknown as ProbeProcess;
}

// stdin 先关等自然退出；还活着就 SIGTERM，宽限后 SIGKILL，定时器 unref 不挡进程退出
export function shutdownProbeProcess(child: ProbeProcess): void {
  try {
    child.stdin?.end();
  } catch {
    /* stdin 已关闭 */
  }
  if (child.exitCode !== null || child.signalCode !== null) return;
  const exited = (): boolean => child.exitCode !== null || child.signalCode !== null;
  const timer = setTimeout(() => {
    if (exited()) return;
    try {
      child.kill("SIGTERM");
    } catch {
      /* 进程已退出 */
    }
    const killer = setTimeout(() => {
      if (exited()) return;
      try {
        child.kill("SIGKILL");
      } catch {
        /* 进程已退出 */
      }
    }, SHORT_KILL_GRACE_MS);
    killer.unref();
  }, SHORT_KILL_GRACE_MS);
  timer.unref();
}
