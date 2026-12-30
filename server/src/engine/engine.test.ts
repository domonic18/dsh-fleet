import { afterEach, describe, expect, it } from "vitest";
import { engineHomeFixture, fakeEngines } from "./engine-fixture.js";
import type { FakeEngine } from "./engine-fixture.js";
import { Engine } from "./engine.js";

const cleanups: (() => void)[] = [];

afterEach(() => {
  for (const cleanup of cleanups.splice(0)) cleanup();
});

function makeEngine(): { engine: Engine; spawned: FakeEngine[] } {
  const fixture = engineHomeFixture();
  cleanups.push(fixture.cleanup);
  const engines = fakeEngines();
  return { engine: new Engine(fixture.options, { spawn: engines.spawn }), spawned: engines.spawned };
}

async function started(): Promise<{ engine: Engine; child: FakeEngine }> {
  const { engine, spawned } = makeEngine();
  const launching = engine.start();
  const child = spawned[0];
  if (child === undefined) throw new Error("引擎未 spawn");
  child.ready();
  await launching;
  return { engine, child };
}

describe("Engine", () => {
  it("启动中重复调用共享同一次启动；就绪后再启动拒绝", async () => {
    const { engine, spawned } = makeEngine();
    expect(engine.state).toBe("idle");
    const first = engine.start();
    const second = engine.start();
    expect(engine.state).toBe("starting");
    expect(spawned).toHaveLength(1);
    spawned[0]?.ready();
    expect(await first).toEqual(await second);
    expect(engine.state).toBe("ready");
    await expect(engine.start()).rejects.toThrow("引擎已在运行");
  });

  it("启动途中 stop：等子进程出来再停掉，不留孤儿", async () => {
    const { engine, spawned } = makeEngine();
    const launching = engine.start();
    const stopping = engine.stop();
    expect(engine.state).toBe("stopping");
    spawned[0]?.ready();
    await launching;
    await stopping;
    expect(engine.state).toBe("stopped");
    expect(spawned[0]?.kills).toEqual(["SIGTERM"]);
  });

  it("启动失败置 error，之后可以再次启动", async () => {
    const { engine, spawned } = makeEngine();
    const failed = engine.start();
    const rejected = expect(failed).rejects.toThrow("引擎提前退出");
    spawned[0]?.exit(1);
    await rejected;
    expect(engine.state).toBe("error");
    const again = engine.start();
    spawned[1]?.ready();
    await again;
    expect(engine.state).toBe("ready");
    expect(spawned).toHaveLength(2);
  });

  it("运行中退出置 error；stop 幂等且重复调用共享同一次停止", async () => {
    const { engine, child } = await started();
    child.resistsKill = true;
    const stopping = engine.stop();
    expect(engine.stop()).toBe(stopping);
    await expect(engine.start()).rejects.toThrow("引擎正在停止");
    expect(child.kills).toEqual(["SIGTERM"]);
    child.exit(0);
    await stopping;
    expect(engine.state).toBe("stopped");
    await expect(engine.stop()).resolves.toBeUndefined();

    const { engine: crashed, child: dead } = await started();
    dead.exit(null, "SIGKILL");
    expect(crashed.state).toBe("error");
    await expect(crashed.stop()).resolves.toBeUndefined();
    expect(crashed.state).toBe("stopped");
  });

  it("还没启动过就 stop：直接进入 stopped", async () => {
    const { engine } = makeEngine();
    await expect(engine.stop()).resolves.toBeUndefined();
    expect(engine.state).toBe("stopped");
  });
});
