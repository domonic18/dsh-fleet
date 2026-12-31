import type { Server } from "node:http";

export const RUNNER_IDLE_EXIT_MS = 15 * 60_000;

export interface IdleSupervisorOptions {
  server: Server;
  // 有回合在跑时绝不休眠
  hasRunningTurns(): boolean;
  idleMs?: number;
  checkMs?: number;
  onIdle(): void;
}

// 按需唤醒、空闲休眠（对齐 orca managed orcad 机制）：无连接且无运行中回合持续 idleMs 即退出
export function startIdleSupervisor(options: IdleSupervisorOptions): { activity(): void; stop(): void } {
  const idleMs = options.idleMs ?? RUNNER_IDLE_EXIT_MS;
  let lastActivity = Date.now();
  const timer = setInterval(() => {
    if (options.hasRunningTurns()) {
      lastActivity = Date.now();
      return;
    }
    options.server.getConnections((error, count) => {
      if (error !== null) return;
      if (count > 0) {
        lastActivity = Date.now();
        return;
      }
      if (Date.now() - lastActivity >= idleMs) {
        clearInterval(timer);
        options.onIdle();
      }
    });
  }, options.checkMs ?? 60_000);
  timer.unref();
  return {
    activity() {
      lastActivity = Date.now();
    },
    stop() {
      clearInterval(timer);
    },
  };
}
