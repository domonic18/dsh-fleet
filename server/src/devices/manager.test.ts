import { describe, expect, it } from "vitest";
import { deviceFixture, okHealthz } from "./devices-fixture.js";

describe("设备管理器", () => {
  it("添加并连接成功：online、healthz 版本核对通过、可取通道", async () => {
    const { manager } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await manager.reconnect("dev-1");
    const view = manager.get("dev-1");
    expect(view.status).toBe("online");
    expect(view.localPort).toBe(41000);
    expect(manager.channel("dev-1")).toBeDefined();
  });

  it("密码认证：密码只落注册表，DeviceView 与 list 一律剥离", async () => {
    const { manager } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "deploy@builder.example:2222", authMethod: "password", password: "s3cret" });
    await manager.reconnect("dev-1");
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
    await manager.reconnect("dev-1");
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
    await manager.reconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("error");
    expect(manager.get("dev-1").detail).toContain("不可达");
  });

  it("主动断开：停隧道、取消重连计划、状态回 offline，重连可再连", async () => {
    const { manager, tunnels, scheduled } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await manager.reconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("online");
    await manager.disconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("offline");
    expect(manager.get("dev-1").detail).toBeUndefined();
    expect(tunnels[0]?.stopped).toBe(true);
    expect(() => manager.channel("dev-1")).toThrow("设备不在线");
    // 断开后隧道退出事件不再触发自动重连
    tunnels[0]?.emitExit();
    expect(scheduled).toHaveLength(0);
    await manager.reconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("online");
  });

  it("在线后隧道意外断开：offline + 退避重连，重连成功回 online", async () => {
    const { manager, tunnels, scheduled } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await manager.reconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("online");
    tunnels[0]?.emitExit();
    expect(manager.get("dev-1").status).toBe("offline");
    expect(manager.get("dev-1").detail).toContain("隧道断开");
    expect(scheduled).toHaveLength(1);
    expect(scheduled[0]?.ms).toBe(1000);
    scheduled[0]?.fn();
    await manager.reconnect("dev-1");
    expect(manager.get("dev-1").status).toBe("online");
    expect(tunnels).toHaveLength(2);
  });

  it("remove：停隧道、取消重连、记录删除", async () => {
    const { manager, tunnels, scheduled } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await manager.reconnect("dev-1");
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
    await manager.reconnect("dev-1");
    await manager.dispose();
    expect(tunnels.every((tunnel) => tunnel.stopped)).toBe(true);
    expect(manager.get("dev-1").status).toBe("offline");
  });

  it("自动安装：隧道打到安装器回报的端口；安装失败落 error 状态", async () => {
    const ready = deviceFixture(okHealthz, { resolveRemotePort: async () => 8902 });
    await ready.manager.add({ sshHost: "nas" });
    await ready.manager.reconnect("dev-1");
    expect(ready.tunnelPorts).toEqual([8902]);
    expect(ready.manager.get("dev-1").status).toBe("online");
    expect(ready.manager.get("dev-1").detail).toBeUndefined();

    const failing = deviceFixture(okHealthz, {
      resolveRemotePort: async () => {
        throw new Error("远端未检测到 Node.js");
      },
    });
    await failing.manager.add({ sshHost: "nas" });
    await failing.manager.reconnect("dev-1");
    expect(failing.manager.get("dev-1").status).toBe("error");
    expect(failing.manager.get("dev-1").detail).toContain("Node.js");
  });

  it("rename 走注册表并保留状态", async () => {
    const { manager } = deviceFixture(okHealthz);
    await manager.add({ sshHost: "nas" });
    await manager.reconnect("dev-1");
    const view = await manager.rename("dev-1", "家里的服务器");
    expect(view.name).toBe("家里的服务器");
    expect(view.status).toBe("online");
  });
});
