import { spawn } from "node:child_process";
import type { ChildProcess } from "node:child_process";
import { createServer } from "node:net";
import { SHORT_KILL_GRACE_MS } from "../shared/process.js";
import { sshConnectionArgs, sshConnectionEnv } from "./ssh-target.js";
import type { DeviceRecord } from "./types.js";
import { SSH_CONNECT_TIMEOUT_S } from "./ssh-target.js";

export interface DeviceTunnel {
  stop(): Promise<void>;
  onExit(handler: () => void): void;
  tail(): string[];
}

export type SpawnProcess = (command: string, args: string[], options: { detached: boolean; stdio: ["ignore", "ignore", "pipe"]; env: NodeJS.ProcessEnv }) => ChildProcess;

// 探一个空闲回环端口给 ssh -L 绑定；拿到即释放，撞口由 ExitOnForwardFailure 兜底
export function allocateLocalPort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const server = createServer();
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      if (address === null || typeof address === "string") {
        reject(new Error("未取得隧道本地端口"));
        return;
      }
      const { port } = address;
      server.close(() => resolve(port));
    });
  });
}

export interface SshTunnelOptions {
  device: DeviceRecord;
  remotePort: number;
  localPort: number;
  spawnProcess?: SpawnProcess;
  killGraceMs?: number;
}

// 每台设备一条 `ssh -N -L` 转发复用全部流量；进程组管理，stop 只停隧道不影响远端 runner 与其 Agent
export function createSshTunnel(options: SshTunnelOptions): DeviceTunnel {
  const spawnProcess = options.spawnProcess ?? ((command, args, spawnOptions) => spawn(command, args, spawnOptions));
  const graceMs = options.killGraceMs ?? SHORT_KILL_GRACE_MS;
  const args = [
    "-N",
    "-T",
    "-L",
    `127.0.0.1:${options.localPort}:127.0.0.1:${options.remotePort}`,
    "-o", "ExitOnForwardFailure=yes",
    "-o", `ConnectTimeout=${SSH_CONNECT_TIMEOUT_S}`,
    "-o", "ServerAliveInterval=15",
    "-o", "ServerAliveCountMax=3",
    ...sshConnectionArgs(options.device),
  ];
  const child = spawnProcess("ssh", args, {
    detached: process.platform !== "win32",
    stdio: ["ignore", "ignore", "pipe"],
    env: { ...process.env, ...sshConnectionEnv(options.device) },
  });
  const tail: string[] = [];
  const handlers: (() => void)[] = [];
  let exited = false;
  let stopPromise: Promise<void> | undefined;

  child.stderr?.setEncoding("utf8");
  child.stderr?.on("data", (chunk: string) => {
    for (const line of chunk.split("\n")) {
      const trimmed = line.trim();
      if (trimmed.length === 0) continue;
      tail.push(trimmed.slice(0, 300));
      if (tail.length > 5) tail.shift();
    }
  });
  child.on("error", (error: Error) => {
    // spawn 失败（无 ssh 二进制）走同一退出路径；原因留进 tail 供设备状态展示
    tail.push(String(error.message).slice(0, 300));
    if (!exited) {
      exited = true;
      for (const handler of handlers.splice(0)) handler();
    }
  });
  child.on("exit", () => {
    if (!exited) {
      exited = true;
      for (const handler of handlers.splice(0)) handler();
    }
  });

  function signal(sig: "SIGTERM" | "SIGKILL"): void {
    if (child.pid === undefined) return;
    try {
      if (process.platform !== "win32") process.kill(-child.pid, sig);
      else child.kill(sig);
    } catch {
      // 进程已退出
    }
  }

  return {
    onExit(handler) {
      if (exited) handler();
      else handlers.push(handler);
    },
    tail: () => [...tail],
    stop() {
      stopPromise ??= new Promise<void>((resolve) => {
        if (exited) {
          resolve();
          return;
        }
        signal("SIGTERM");
        const killTimer = setTimeout(() => signal("SIGKILL"), graceMs);
        killTimer.unref();
        child.on("exit", () => {
          clearTimeout(killTimer);
          resolve();
        });
        // error 路径没有 exit 兜底
        child.on("error", () => {
          clearTimeout(killTimer);
          resolve();
        });
      });
      return stopPromise;
    },
  };
}
