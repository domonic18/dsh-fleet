import { describe, expect, it, vi } from "vitest";
import { startIdleSupervisor } from "./idle.js";

// 假 server：连接数由测试控制
function fakeServer() {
  return { connections: 0, getConnections(callback: (error: Error | null, count: number) => void) { callback(null, this.connections); } };
}

describe("runner 空闲休眠", () => {
  it("无连接且无回合，超过 idleMs 触发 onIdle", async () => {
    vi.useFakeTimers();
    const server = fakeServer();
    let idled = false;
    const idle = startIdleSupervisor({
      server: server as never,
      hasRunningTurns: () => false,
      idleMs: 15 * 60_000,
      checkMs: 60_000,
      onIdle: () => {
        idled = true;
      },
    });
    void idle;
    await vi.advanceTimersByTimeAsync(14 * 60_000);
    expect(idled).toBe(false);
    await vi.advanceTimersByTimeAsync(2 * 60_000);
    expect(idled).toBe(true);
    vi.useRealTimers();
  });

  it("有连接或有回合时刷新活动，不休眠；请求活动同样刷新", async () => {
    vi.useFakeTimers();
    const server = fakeServer();
    let idled = false;
    let running = true;
    const idle = startIdleSupervisor({
      server: server as never,
      hasRunningTurns: () => running,
      idleMs: 10 * 60_000,
      checkMs: 60_000,
      onIdle: () => {
        idled = true;
      },
    });
    await vi.advanceTimersByTimeAsync(30 * 60_000);
    expect(idled).toBe(false);
    running = false;
    server.connections = 2;
    await vi.advanceTimersByTimeAsync(30 * 60_000);
    expect(idled).toBe(false);
    server.connections = 0;
    await vi.advanceTimersByTimeAsync(5 * 60_000);
    idle.activity();
    await vi.advanceTimersByTimeAsync(9 * 60_000);
    expect(idled).toBe(false);
    await vi.advanceTimersByTimeAsync(2 * 60_000);
    expect(idled).toBe(true);
    vi.useRealTimers();
  });
});
