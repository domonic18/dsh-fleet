import { EventEmitter } from "node:events";
import { PassThrough } from "node:stream";
import { afterEach, describe, expect, it, vi } from "vitest";
import { createSshTunnel as realCreateSshTunnel } from "./tunnel.js";
import { reconnectBackoffMs } from "./manager.js";

// 假子进程：记录信号、可手动触发 exit / error
function fakeChild() {
  const child = new EventEmitter() as EventEmitter & { pid: number; killed: string[]; stderr: PassThrough };
  child.pid = 4242;
  child.killed = [];
  child.stderr = new PassThrough();
  return child;
}

afterEach(() => {
  vi.restoreAllMocks();
});

describe("SSH 隧道", () => {
  it("启动参数：-N -T -L 回环转发 + BatchMode + ExitOnForwardFailure + KeepAlive，别名是单个 argv 元素", () => {
    const child = fakeChild();
    const calls: { command: string; args: string[] }[] = [];
    realCreateSshTunnel({
      alias: "nas",
      remotePort: 8900,
      localPort: 43210,
      spawnProcess: (command, args) => {
        calls.push({ command, args });
        return child as never;
      },
    });
    expect(calls).toHaveLength(1);
    expect(calls[0]?.command).toBe("ssh");
    const { args } = calls[0]!;
    expect(args.slice(0, 4)).toEqual(["-N", "-T", "-L", "127.0.0.1:43210:127.0.0.1:8900"]);
    expect(args).toContain("BatchMode=yes");
    expect(args).toContain("ExitOnForwardFailure=yes");
    expect(args).toContain("ServerAliveInterval=15");
    expect(args.at(-1)).toBe("nas");
  });

  it("stop：整组 SIGTERM，宽限后 SIGKILL，退出回调只触发一次", async () => {
    vi.useFakeTimers();
    const groupKills: string[] = [];
    vi.spyOn(process, "kill").mockImplementation((...args: unknown[]) => {
      groupKills.push(String(args[1]));
      return true;
    });
    const child = fakeChild();
    const tunnel = realCreateSshTunnel({ alias: "nas", remotePort: 8900, localPort: 43210, spawnProcess: () => child as never, killGraceMs: 500 });
    let exits = 0;
    tunnel.onExit(() => {
      exits += 1;
    });
    const stopped = tunnel.stop();
    expect(groupKills).toEqual(["SIGTERM"]);
    await vi.advanceTimersByTimeAsync(600);
    expect(groupKills).toEqual(["SIGTERM", "SIGKILL"]);
    child.emit("exit", 0);
    await stopped;
    expect(exits).toBe(1);
    // 重复 stop 共享同一次收尾
    await tunnel.stop();
    expect(exits).toBe(1);
    vi.useRealTimers();
  });

  it("stderr 留尾 5 行供诊断；进程退出触发 onExit", () => {
    const child = fakeChild();
    const tunnel = realCreateSshTunnel({ alias: "nas", remotePort: 8900, localPort: 43210, spawnProcess: () => child as never });
    let exited = false;
    tunnel.onExit(() => {
      exited = true;
    });
    for (let index = 0; index < 8; index += 1) child.stderr.write(`line-${index}\n`);
    expect(tunnel.tail()).toEqual(["line-3", "line-4", "line-5", "line-6", "line-7"]);
    child.emit("exit", 255);
    expect(exited).toBe(true);
  });

  it("重连退避：1s 指数到 30s 封顶", () => {
    expect([0, 1, 2, 5, 20].map(reconnectBackoffMs)).toEqual([1000, 2000, 4000, 30000, 30000]);
  });
});
