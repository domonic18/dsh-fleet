import { describe, expect, it } from "vitest";
import { deviceFixture, okHealthz, waitFor } from "./devices-fixture.js";
import type { Healthz } from "./devices-fixture.js";
import type { DeviceManager } from "./manager.js";

const token = "a".repeat(64);

// 永不落地的 healthz：让连接尝试停在通道请求上，测试打断（断开 / 重连 / 隧道退出）
const pendingHealthz: Healthz = () => new Promise(() => undefined);

function deferredHealthz() {
  let release: (() => void) | undefined;
  const healthz: Healthz = () =>
    new Promise((resolve) => {
      release = () => resolve({ status: 200, text: JSON.stringify({ ok: true, version: "0.2.0" }) });
    });
  return { healthz, release: () => release?.() };
}

// 添加本身就会发起连接：等它落地（online 或 error），别用重连去「等」——重连会放弃进行中的尝试重新发起
async function connected(manager: DeviceManager): Promise<void> {
  await waitFor(() => ["online", "error"].includes(manager.get("dev-1").status));
}

describe("设备管理器", () => {
  it("添加并连接成功：online、healthz 版本核对通过、可取通道", async () => {
    const { manager } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    const view = manager.get("dev-1");
    expect(view.status).toBe("online");
    expect(view.localPort).toBe(41000);
    expect(manager.channel("dev-1")).toBeDefined();
  });

  it("密码认证：密码只落注册表，DeviceView 与 list 一律剥离", async () => {
    const { manager } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "deploy@builder.example:2222", authMethod: "password", password: "s3cret" });
    await connected(manager);
    const view = manager.get("dev-1");
    expect(view.status).toBe("online");
    expect(view.username).toBe("deploy");
    expect(view.port).toBe(2222);
    expect("password" in view).toBe(false);
    expect(JSON.stringify(manager.list())).not.toContain("s3cret");
    // 注册表内部仍持有密码供隧道使用
    expect(JSON.stringify(view)).not.toContain("s3cret");
  });

  it("版本不符：error 并说明两端版本，隧道被停掉", async () => {
    const { manager, tunnels } = deviceFixture(async () => ({ status: 200, text: JSON.stringify({ ok: true, version: "0.1.0" }) }));
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    expect(manager.get("dev-1").status).toBe("error");
    expect(manager.get("dev-1").detail).toContain("版本不符");
    expect(tunnels[0]?.stopped).toBe(true);
    expect(() => manager.channel("dev-1")).toThrow("设备不在线");
  });

  it("runner 不可达：轮询到超时后 error", async () => {
    const { manager } = deviceFixture(async () => {
      throw new Error("connect ECONNREFUSED");
    });
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    expect(manager.get("dev-1").status).toBe("error");
    expect(manager.get("dev-1").detail).toContain("不可达");
  });

  it("主动断开：停隧道、取消重连计划、状态回 offline，重连可再连；断开期间 connectAll 不碰它", async () => {
    const { manager, tunnels, scheduled } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    expect(manager.get("dev-1").status).toBe("online");
    await manager.disconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("offline");
    expect(manager.get("dev-1").detail).toBeUndefined();
    expect(manager.get("dev-1").paused).toBe(true);
    expect(tunnels[0]?.stopped).toBe(true);
    expect(() => manager.channel("dev-1")).toThrow("设备不在线");
    // 断开后隧道退出事件不再触发自动重连
    tunnels[0]?.emitExit();
    expect(scheduled).toHaveLength(0);
    manager.connectAll();
    await new Promise((resolve) => setImmediate(resolve));
    expect(manager.get("dev-1").status).toBe("offline");
    expect(tunnels).toHaveLength(1);
    await manager.reconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("online");
    expect(manager.get("dev-1").paused).toBeUndefined();
  });

  it("在线后隧道意外断开：offline + 带抖动的退避重连，重连成功回 online", async () => {
    const { manager, tunnels, scheduled } = deviceFixture(okHealthz, { random: () => 0.5 });
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    expect(manager.get("dev-1").status).toBe("online");
    tunnels[0]?.emitExit();
    expect(manager.get("dev-1").status).toBe("offline");
    expect(manager.get("dev-1").detail).toContain("隧道断开");
    expect(scheduled).toHaveLength(1);
    expect(scheduled[0]?.ms).toBe(1500);
    scheduled[0]?.fn();
    await waitFor(() => manager.get("dev-1").status === "online");
    expect(tunnels).toHaveLength(2);
  });

  it("隧道在连接阶段退出：状态带 ssh 的真实原因；初始尝试加 5 次重试都没连上就停在 error", async () => {
    const { manager, tunnels, scheduled } = deviceFixture(pendingHealthz, { tunnelTail: ["deadwalk@nas: Permission denied (publickey)."] });
    await manager.add({ sshHost: "nas" });
    for (let attempt = 0; attempt < 6; attempt += 1) {
      await waitFor(() => tunnels.length === attempt + 1);
      expect(manager.get("dev-1").status).toBe("connecting");
      tunnels.at(-1)?.emitExit();
      if (attempt < 5) {
        expect(manager.get("dev-1").status).toBe("offline");
        expect(manager.get("dev-1").detail).toContain("Permission denied (publickey).");
        expect(scheduled).toHaveLength(1);
        scheduled[0]?.fn();
      }
    }
    expect(manager.get("dev-1").status).toBe("error");
    expect(manager.get("dev-1").detail).toContain("已停止自动重连");
    expect(scheduled).toHaveLength(0);
  });

  it("断开打断进行中的连接：healthz 落地后不会把设备改回 online", async () => {
    const { healthz, release } = deferredHealthz();
    const { manager, tunnels } = deviceFixture(healthz);
    await manager.add({ sshHost: "nas" });
    await waitFor(() => tunnels.length === 1);
    await manager.disconnect("dev-1");
    release();
    await new Promise((resolve) => setImmediate(resolve));
    expect(manager.get("dev-1").status).toBe("offline");
    expect(tunnels[0]?.stopped).toBe(true);
    expect(() => manager.channel("dev-1")).toThrow("设备不在线");
  });

  it("重连不搭进行中的连接：放弃旧尝试重新发起", async () => {
    const { healthz, release } = deferredHealthz();
    const { manager, tunnels } = deviceFixture(healthz);
    await manager.add({ sshHost: "nas" });
    await waitFor(() => tunnels.length === 1);
    const reconnected = manager.reconnect("dev-1");
    await waitFor(() => tunnels.length === 2);
    expect(tunnels[0]?.stopped).toBe(true);
    release();
    await reconnected;
    expect(manager.get("dev-1").status).toBe("online");
  });

  it("wake：在线设备的后端没了（runner 休眠退出）时按重连处理", async () => {
    const { manager, tunnels } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    manager.wake("dev-1");
    expect(manager.get("dev-1").status).toBe("connecting");
    expect(() => manager.channel("dev-1")).toThrow("设备不在线");
    manager.wake("dev-1"); // 重连进行中再唤醒是空操作
    await waitFor(() => manager.get("dev-1").status === "online");
    expect(tunnels).toHaveLength(2);
  });

  it("remove：停隧道、取消重连、记录删除", async () => {
    const { manager, tunnels, scheduled } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    tunnels[0]?.emitExit();
    expect(scheduled).toHaveLength(1);
    await manager.remove("dev-1");
    expect(scheduled).toHaveLength(0);
    expect(() => manager.get("dev-1")).toThrow();
    expect(manager.list()).toEqual([]);
  });

  it("dispose：全部隧道停止", async () => {
    const { manager, tunnels } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    await manager.dispose();
    expect(tunnels.every((tunnel) => tunnel.stopped)).toBe(true);
    expect(manager.get("dev-1").status).toBe("offline");
  });

  it("自动安装：隧道打到安装器回报的端口；安装失败落 error 状态", async () => {
    const ready = deviceFixture(okHealthz, { resolveRemotePort: async () => ({ port: 8902, token }) });
    await ready.manager.add({ sshHost: "nas" });
    await connected(ready.manager);
    expect(ready.tunnelPorts).toEqual([8902]);
    expect(ready.manager.get("dev-1").status).toBe("online");
    expect(ready.manager.get("dev-1").detail).toBeUndefined();

    const failing = deviceFixture(okHealthz, {
      resolveRemotePort: async () => {
        throw new Error("远端未检测到 Node.js");
      },
    });
    await failing.manager.add({ sshHost: "nas" });
    await connected(failing.manager);
    expect(failing.manager.get("dev-1").status).toBe("error");
    expect(failing.manager.get("dev-1").detail).toContain("Node.js");
  });

  it("rename 走注册表并保留状态", async () => {
    const { manager } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    const view = await manager.rename("dev-1", "家里的服务器");
    expect(view.name).toBe("家里的服务器");
    expect(view.status).toBe("online");
  });

  it("编辑连接：连接参数变了就断开重连；只改名称不动隧道；主动断开过的设备保持断开", async () => {
    const { manager, tunnels } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    expect(tunnels).toHaveLength(1);

    await manager.update("dev-1", { name: "NAS" });
    expect(manager.get("dev-1").name).toBe("NAS");
    expect(tunnels).toHaveLength(1);

    const editing = await manager.update("dev-1", { port: 2222 });
    expect(editing.status).toBe("connecting"); // 不阻塞编辑请求，连接在后台进行
    await waitFor(() => tunnels.length === 2);
    await manager.reconnect("dev-1"); // 等更新触发的自动重连落地
    expect(tunnels[0]?.stopped).toBe(true);
    expect(tunnels).toHaveLength(3);
    expect(manager.get("dev-1").status).toBe("online");
    expect(manager.get("dev-1").port).toBe(2222);

    await manager.disconnect("dev-1");
    await manager.update("dev-1", { port: 2200 });
    await new Promise((resolve) => setImmediate(resolve));
    expect(manager.get("dev-1").status).toBe("offline");
    expect(tunnels).toHaveLength(3);
  });

  it("connectAll：已添加且未暂停的设备都发起连接", async () => {
    const { manager, tunnels } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await connected(manager);
    await manager.disconnect("dev-1");
    manager.connectAll();
    await new Promise((resolve) => setImmediate(resolve));
    expect(manager.get("dev-1").status).toBe("offline");
    await manager.reconnect("dev-1");
    manager.connectAll(); // 已在线的设备不重连
    await new Promise((resolve) => setImmediate(resolve));
    expect(tunnels).toHaveLength(2);
    expect(manager.get("dev-1").status).toBe("online");
  });
});
