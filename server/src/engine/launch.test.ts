import { afterEach, describe, expect, it, vi } from "vitest";
import { EngineHome } from "./home.js";
import { launchEngine, stopEngine } from "./launch.js";
import { engineHomeFixture, FakeEngine, fakeEngines } from "./engine-fixture.js";

const BOOT_TIMEOUT_MS = 60_000;
const cleanups: (() => void)[] = [];

afterEach(() => {
  vi.useRealTimers();
  for (const cleanup of cleanups.splice(0)) cleanup();
});

function home(): EngineHome {
  const fixture = engineHomeFixture();
  cleanups.push(fixture.cleanup);
  return new EngineHome(fixture.options);
}

function only(engines: { spawned: FakeEngine[] }): FakeEngine {
  const child = engines.spawned[0];
  if (child === undefined) throw new Error("引擎未 spawn");
  return child;
}

describe("launchEngine", () => {
  it("解析 token URL 得到端口与 token，之后撤掉输出收集、管道保持排空", async () => {
    const engines = fakeEngines();
    const launched = launchEngine(home(), engines.spawn);
    const child = only(engines);
    child.ready();
    expect(await launched).toMatchObject({ port: 41234, token: "fake-token_1" });
    expect(child.stdout.listenerCount("data")).toBe(0);
    expect(child.stderr.listenerCount("data")).toBe(0);
    expect(child.stdout.readableFlowing).toBe(true);
  });

  it("启动超时：杀掉子进程再拒绝，不留孤儿引擎", async () => {
    vi.useFakeTimers();
    const engines = fakeEngines();
    const launched = launchEngine(home(), engines.spawn);
    const rejected = expect(launched).rejects.toThrow("未打印 token URL");
    await vi.advanceTimersByTimeAsync(BOOT_TIMEOUT_MS - 1);
    expect(only(engines).kills).toEqual([]);
    await vi.advanceTimersByTimeAsync(1);
    await rejected;
    expect(only(engines).kills).toEqual(["SIGKILL"]);
  });

  it("引擎提前退出或 spawn 失败：拒绝并撤掉收集器", async () => {
    const early = fakeEngines();
    const earlyLaunch = launchEngine(home(), early.spawn);
    const earlyRejected = expect(earlyLaunch).rejects.toThrow("引擎提前退出（code 1）");
    only(early).exit(1);
    await earlyRejected;
    expect(only(early).stdout.listenerCount("data")).toBe(0);

    const failed = fakeEngines();
    const failedLaunch = launchEngine(home(), failed.spawn);
    const failedRejected = expect(failedLaunch).rejects.toThrow("spawn dsh ENOENT");
    only(failed).fail("spawn dsh ENOENT");
    await failedRejected;
  });

  it("stopEngine：SIGTERM 后退出即 resolve；已退出（含被信号杀死）的直接 resolve", async () => {
    const engines = fakeEngines();
    const launched = launchEngine(home(), engines.spawn);
    const child = only(engines);
    child.ready();
    await launched;
    child.resistsKill = true;
    const stopped = stopEngine(child);
    expect(child.kills).toEqual(["SIGTERM"]);
    child.exit(0);
    await expect(stopped).resolves.toBeUndefined();

    const killed = new FakeEngine();
    killed.exit(null, "SIGKILL");
    await expect(stopEngine(killed)).resolves.toBeUndefined();
    expect(killed.kills).toEqual([]);
  });

  it("stopEngine：宽限期内不退出则 SIGKILL 并拒绝", async () => {
    vi.useFakeTimers();
    const engines = fakeEngines();
    const launched = launchEngine(home(), engines.spawn);
    const child = only(engines);
    child.ready();
    await launched;
    child.resistsKill = true;
    const stopped = stopEngine(child);
    const rejected = expect(stopped).rejects.toThrow("已 SIGKILL");
    await vi.advanceTimersByTimeAsync(5000);
    await rejected;
    expect(child.kills).toEqual(["SIGTERM", "SIGKILL"]);
  });
});
