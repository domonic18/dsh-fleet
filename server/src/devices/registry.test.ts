import { describe, expect, it } from "vitest";
import { memoryTable } from "../agents/memory-table-fixture.js";
import { StatusError } from "../shared/errors.js";
import { createDeviceRegistry } from "./registry.js";
import { deviceProblems } from "./types.js";
import type { DeviceRecord } from "./types.js";

function fixture() {
  const table = memoryTable<DeviceRecord>();
  const registry = createDeviceRegistry({ table, newId: () => "dev-1", now: () => new Date("2026-12-31T00:00:00Z") });
  return { table, registry };
}

describe("设备注册表", () => {
  it("添加：缺省名称回落别名、目录回落 ~/work，落库可列出", async () => {
    const { registry } = fixture();
    const device = await registry.add({ sshHost: "nas" });
    expect(device).toEqual({ id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00.000Z" });
    expect(registry.list()).toHaveLength(1);
    expect(registry.get("dev-1").name).toBe("nas");
  });

  it("添加：自定义名称与目录去除首尾空白", async () => {
    const { registry } = fixture();
    const device = await registry.add({ sshHost: "builder", name: "  构建机  ", remoteDir: " ~/ci " });
    expect(device.name).toBe("构建机");
    expect(device.remoteDir).toBe("~/ci");
  });

  it("别名不合法 400、重复别名 409、未知设备 404", async () => {
    const { registry } = fixture();
    await expect(registry.add({ sshHost: "bad alias" })).rejects.toMatchObject({ status: 400 });
    await expect(registry.add({ sshHost: "-leading-dash" })).rejects.toMatchObject({ status: 400 });
    await registry.add({ sshHost: "nas" });
    await expect(registry.add({ sshHost: "nas" })).rejects.toMatchObject({ status: 409 });
    await expect(registry.add({ sshHost: "nas" })).rejects.toBeInstanceOf(StatusError);
    try {
      registry.get("missing");
      expect.unreachable("未知设备应 404");
    } catch (error) {
      expect(error).toBeInstanceOf(StatusError);
      expect((error as StatusError).status).toBe(404);
    }
    await expect(registry.remove("missing")).rejects.toMatchObject({ status: 404 });
  });

  it("重命名：空名 400，成功后读回新名", async () => {
    const { registry } = fixture();
    await registry.add({ sshHost: "nas" });
    await expect(registry.rename("dev-1", "  ")).rejects.toMatchObject({ status: 400 });
    const renamed = await registry.rename("dev-1", "家里的服务器");
    expect(renamed.name).toBe("家里的服务器");
    expect(registry.get("dev-1").name).toBe("家里的服务器");
  });

  it("删除后列表为空", async () => {
    const { registry, table } = fixture();
    await registry.add({ sshHost: "nas" });
    await registry.remove("dev-1");
    expect(registry.list()).toEqual([]);
    expect(table.map.has("dev-1")).toBe(false);
  });

  it("记录校验：未知字段与坏别名被挡", () => {
    const good: DeviceRecord = { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z" };
    expect(deviceProblems(good)).toEqual([]);
    expect(deviceProblems({ ...good, sshHost: "bad alias" })).toContain("sshHost 须为 ~/.ssh/config 的 Host 别名");
    expect(deviceProblems({ ...good, extra: true } as unknown as DeviceRecord)).toContain("未知或缺失字段");
  });
});
