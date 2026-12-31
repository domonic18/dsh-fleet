import { EventEmitter } from "node:events";
import fs from "node:fs";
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
      device: { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z" },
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
    expect(args).toContain("StrictHostKeyChecking=accept-new");
    expect(args).toContain("ConnectTimeout=10");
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
    const tunnel = realCreateSshTunnel({ device: { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z" }, remotePort: 8900, localPort: 43210, spawnProcess: () => child as never, killGraceMs: 500 });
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
    const tunnel = realCreateSshTunnel({ device: { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z" }, remotePort: 8900, localPort: 43210, spawnProcess: () => child as never });
    let exited = false;
    tunnel.onExit(() => {
      exited = true;
    });
    for (let index = 0; index < 8; index += 1) child.stderr.write(`line-${index}\n`);
    expect(tunnel.tail()).toEqual(["line-3", "line-4", "line-5", "line-6", "line-7"]);
    child.emit("exit", 255);
    expect(exited).toBe(true);
  });

  it("身份文件与密码认证：-i / 端口 / 用户名进 argv，密码只经 SSH_ASKPASS 环境变量", () => {
    const child = fakeChild();
    const calls: { args: string[]; env: NodeJS.ProcessEnv }[] = [];
    const device = {
      id: "dev-1", name: "box", sshHost: "builder.example", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z",
      username: "deploy", port: 2222, authMethod: "password" as const, password: "s3cret",
    };
    realCreateSshTunnel({ device, remotePort: 8900, localPort: 43210, spawnProcess: (_command, args, options) => {
      calls.push({ args, env: options.env });
      return child as never;
    } });
    const { args, env } = calls[0]!;
    expect(args).toContain("BatchMode=no");
    expect(args).not.toContain("BatchMode=yes");
    expect(args).toContain("NumberOfPasswordPrompts=1");
    // 密码认证不做 accept-new：指纹未确认前绝不送出密码
    expect(args).toContain("StrictHostKeyChecking=yes");
    expect(args).not.toContain("StrictHostKeyChecking=accept-new");
    expect(args.slice(args.indexOf("-p"), args.indexOf("-p") + 2)).toEqual(["-p", "2222"]);
    expect(args.at(-1)).toBe("deploy@builder.example");
    expect(env.FLEET_DEVICE_PASSWORD).toBe("s3cret");
    expect(env.SSH_ASKPASS_REQUIRE).toBe("force");
    expect(env.SSH_ASKPASS).toBeTruthy();
    expect(args.join(" ")).not.toContain("s3cret");
    expect(fs.readFileSync(String(env.SSH_ASKPASS), "utf8")).toContain("FLEET_DEVICE_PASSWORD");

    const { password: _password, ...withoutPassword } = device;
    void _password;
    realCreateSshTunnel({
      device: { ...withoutPassword, authMethod: "identity", identityFile: "~/.ssh/id_ed25519" },
      remotePort: 8900, localPort: 43210, spawnProcess: (_command, nextArgs, options) => {
        expect(nextArgs).toContain("BatchMode=yes");
        expect(nextArgs.slice(nextArgs.indexOf("-i"), nextArgs.indexOf("-i") + 2)).toEqual(["-i", "~/.ssh/id_ed25519"]);
        expect(nextArgs).toContain("IdentitiesOnly=yes");
        expect(options.env.SSH_ASKPASS).toBeUndefined();
        return child as never;
      },
    });
  });

  it("spawn 失败（无 ssh 二进制）：原因进 tail，并触发 onExit", () => {
    const child = fakeChild();
    const tunnel = realCreateSshTunnel({ device: { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z" }, remotePort: 8900, localPort: 43210, spawnProcess: () => child as never });
    let exited = false;
    tunnel.onExit(() => {
      exited = true;
    });
    child.emit("error", new Error("spawn ssh ENOENT"));
    expect(tunnel.tail()).toEqual(["spawn ssh ENOENT"]);
    expect(exited).toBe(true);
  });

  it("重连退避：1s 指数到 30s 封顶", () => {
    expect([0, 1, 2, 5, 20].map(reconnectBackoffMs)).toEqual([1000, 2000, 4000, 30000, 30000]);
  });
});
