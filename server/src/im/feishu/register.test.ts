import { gunzipSync } from "node:zlib";
import { describe, expect, it, vi } from "vitest";
import { beginRegistration, pollRegistration, switchToLark } from "./register.js";
import type { RegistrationSession } from "./register.js";

function fakeFetch(responses: { status?: number; body: unknown }[]): { calls: { url: string; params: URLSearchParams }[]; fetch: typeof globalThis.fetch } {
  const calls: { url: string; params: URLSearchParams }[] = [];
  let index = 0;
  const fetch = vi.fn(async (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const entry = responses[Math.min(index, responses.length - 1)] ?? { body: {} };
    index += 1;
    calls.push({ url: String(input), params: new URLSearchParams(String(init?.body ?? "")) });
    return new Response(typeof entry.body === "string" ? entry.body : JSON.stringify(entry.body), { status: entry.status ?? 200 });
  }) as unknown as typeof globalThis.fetch;
  return { calls, fetch };
}

const SESSION: RegistrationSession = {
  deviceCode: "dc-1",
  verificationUrl: "https://open.feishu.cn/page/launcher?user_code=ABCD",
  expiresAt: 60_000,
  intervalSec: 5,
  region: "feishu",
  pollRegion: "feishu",
};

describe("扫码创建", () => {
  it("begin：拿设备码，验证链接带权限事件且不预填 name/desc、不传 createOnly（允许新建或选已有）", async () => {
    const { calls, fetch } = fakeFetch([
      { body: {} },
      { body: { device_code: "dc-1", verification_uri: "https://open.feishu.cn/page/launcher", user_code: "ABCD", expires_in: 600, interval: 5 } },
    ]);
    const session = await beginRegistration({ fetch, now: () => 1000 });
    expect(calls).toHaveLength(2);
    expect(calls[1]?.url).toBe("https://accounts.feishu.cn/oauth/v1/app/registration");
    expect(calls[1]?.params.get("action")).toBe("begin");
    expect(calls[1]?.params.get("archetype")).toBe("PersonalAgent");
    expect(calls[1]?.params.get("request_user_info")).toBe("open_id");

    const url = new URL(session.verificationUrl);
    expect(url.searchParams.get("user_code")).toBe("ABCD");
    expect(url.searchParams.get("createOnly")).toBeNull();
    expect(url.searchParams.get("name")).toBeNull();
    expect(url.searchParams.get("desc")).toBeNull();
    expect(session.expiresAt).toBe(601000);
    expect(session.intervalSec).toBe(5);
    const addons = JSON.parse(gunzipSync(Buffer.from(url.searchParams.get("addons") ?? "", "base64url")).toString("utf8")) as {
      scopes: { tenant: string[] };
      events: { items: { tenant: string[] } };
      callbacks?: unknown;
    };
    expect(addons.scopes.tenant).toEqual(["im:message:send_as_bot", "im:message:update", "im:message.p2p_msg:readonly"]);
    expect(addons.events.items.tenant).toEqual(["im.message.receive_v1"]);
    expect(addons.callbacks).toBeUndefined();
  });

  it("begin：服务端直接给 verification_uri_complete 时保留原参数且不塞 createOnly", async () => {
    const { fetch } = fakeFetch([
      { body: {} },
      { body: { device_code: "dc-2", verification_uri_complete: "https://open.feishu.cn/page/launcher?user_code=ZZ11&foo=bar", expire_in: 300, interval: 3 } },
    ]);
    const session = await beginRegistration({ fetch, now: () => 2000 });
    const url = new URL(session.verificationUrl);
    expect(url.searchParams.get("foo")).toBe("bar");
    expect(url.searchParams.get("user_code")).toBe("ZZ11");
    expect(url.searchParams.get("createOnly")).toBeNull();
    expect(session.expiresAt).toBe(302000);
  });

  it("begin 拿不到设备码就抛错", async () => {
    const { fetch } = fakeFetch([{ body: {} }, { status: 500, body: "boom" }]);
    await expect(beginRegistration({ fetch })).rejects.toThrow("扫码创建失败");
  });

  it("poll：pending → slow_down 间隔加 5 秒 → 成功带密钥与所有者", async () => {
    const { fetch } = fakeFetch([
      { body: { error: "authorization_pending" } },
      { body: { error: "slow_down" } },
      { body: { code: 0, client_id: "cli_app1", client_secret: "sec-1", user_info: { open_id: "ou_owner", name: "张三", tenant_name: "测试租户", tenant_brand: "feishu" } } },
    ]);
    const pending = await pollRegistration(SESSION, { fetch, now: () => 0 });
    expect(pending).toEqual({ status: "pending", intervalSec: 5 });
    const slowed = await pollRegistration(SESSION, { fetch, now: () => 0 });
    expect(slowed).toEqual({ status: "pending", intervalSec: 10 });
    const done = await pollRegistration(SESSION, { fetch, now: () => 0 });
    expect(done).toMatchObject({ status: "completed", appId: "cli_app1", appSecret: "sec-1", ownerOpenId: "ou_owner", ownerName: "张三", tenantName: "测试租户", brand: "feishu" });
  });

  it("poll：Lark 租户先改轮询域名，随后按 lark 收尾", async () => {
    const { fetch } = fakeFetch([
      { body: { error: "authorization_pending", user_info: { tenant_brand: "lark" } } },
      { body: { code: 0, client_id: "cli_app2", client_secret: "sec-2", user_info: { open_id: "ou_2", tenant_brand: "lark" } } },
    ]);
    const pending = await pollRegistration(SESSION, { fetch, now: () => 0 });
    expect(pending).toMatchObject({ status: "pending", switchToLark: true });
    const session = switchToLark(SESSION);
    expect(session.pollRegion).toBe("lark");
    const done = await pollRegistration(session, { fetch, now: () => 0 });
    expect(done).toMatchObject({ status: "completed", brand: "lark" });
  });

  it("poll：过期、被拒绝、服务端错误各自落状态", async () => {
    for (const [body, expected] of [
      [{ error: "expired_token" }, { status: "expired" }],
      [{ error: "access_denied", error_description: "用户拒绝" }, { status: "denied", message: "用户拒绝" }],
      [{ error: "server_error" }, { status: "error", message: "server_error" }],
    ] as const) {
      const { fetch } = fakeFetch([{ body }]);
      expect(await pollRegistration(SESSION, { fetch, now: () => 0 })).toEqual(expected);
    }
    const { fetch } = fakeFetch([{ body: { error: "authorization_pending" } }]);
    expect(await pollRegistration(SESSION, { fetch, now: () => 60_000 })).toEqual({ status: "expired" });
  });
});
