import { afterEach, describe, expect, it } from "vitest";
import { DshRpcError } from "../dsh-client/envelope.js";
import { createDshBridge } from "./dsh-bridge.js";
import { startFakeDsh } from "./dsh-fake-server-fixture.js";
import { toHttpError } from "./dsh-rpc.js";

const cleanups: (() => Promise<void>)[] = [];

afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
});

describe("dsh-rpc 错误映射", () => {
  it("登记过的错误码映射 HTTP 状态与中文文案，未登记的按 502 透传宿主消息", () => {
    expect(toHttpError(new DshRpcError("session/not-found", "gone", undefined))).toMatchObject({ status: 404, message: "会话不存在" });
    expect(toHttpError(new DshRpcError("gateway/bad-request", "bad args", undefined))).toMatchObject({
      status: 400,
      message: "bad args",
    });
    expect(toHttpError(new DshRpcError("client/timeout", "models/catalog 在 30ms 内没有响应", undefined))).toMatchObject({
      status: 504,
      message: "dsh 引擎响应超时，请稍后重试",
    });
    expect(toHttpError(new DshRpcError("host/unknown", "boom", undefined))).toMatchObject({ status: 502, message: "host/unknown: boom" });
  });
});

describe("dsh-client 调用超时", () => {
  it("引擎收下请求不回包：到宽限期报 client/timeout，不无限挂起；其余方法照常", async () => {
    const fake = await startFakeDsh();
    const bridge = createDshBridge({ endpoint: fake.endpoint });
    cleanups.push(async () => {
      bridge.dispose();
      await fake.close();
    });
    const client = await bridge.client();
    fake.hang.add("models/catalog");
    await expect(client.call("models/catalog", {}, { timeoutMs: 200 })).rejects.toMatchObject({ code: "client/timeout" });
    expect(fake.apiCalls.map((call) => call.method)).toContain("models/catalog");
    expect(await client.permissionCatalog()).toMatchObject({ defaultPreset: "default" });
  });
});
