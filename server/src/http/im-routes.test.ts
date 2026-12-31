import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import type { Server } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it } from "vitest";
import { setup, workspaceAndConversation } from "../agents/manager-fixture.js";
import type { SetupCtx } from "../agents/manager-fixture.js";
import { createFeishuAdapter } from "../im/feishu/adapter.js";
import type { FeishuAdapter } from "../im/feishu/adapter.js";
import { createLarkCli } from "../im/feishu/cli.js";
import { fakeAdapter } from "../im/im-fixture.js";
import type { FakeAdapter } from "../im/im-fixture.js";
import { createImService } from "../im/service.js";
import type { ImService } from "../im/service.js";
import { createFleetServer, listen } from "../server.js";
import { json, post } from "./http-fixture.js";

const LARK_FIXTURE = fileURLToPath(new URL("../im/feishu/lark-fixture.mjs", import.meta.url));
const ROOTS: string[] = [];
const SERVERS: Server[] = [];

afterEach(async () => {
  for (const server of SERVERS.splice(0)) {
    server.closeAllConnections();
    await new Promise<void>((resolve) => server.close(() => resolve()));
  }
  for (const root of ROOTS.splice(0)) rmSync(root, { recursive: true, force: true });
  for (const key of Object.keys(process.env)) {
    if (key.startsWith("LARK_FX_")) delete process.env[key];
  }
});

interface Rig {
  base: URL;
  ctx: SetupCtx;
  conversationId: string;
  adapter: FakeAdapter;
  service: ImService;
  feishu: FeishuAdapter;
}

function fakeFetch(responses: unknown[]): typeof globalThis.fetch {
  let index = 0;
  return (async (): Promise<Response> => {
    const body = responses[Math.min(index, responses.length - 1)];
    index += 1;
    return new Response(JSON.stringify(body), { status: 200 });
  }) as unknown as typeof globalThis.fetch;
}

async function rig(input: { registration?: unknown[]; withIm?: boolean } = {}): Promise<Rig> {
  const ctx = setup();
  const { conversation } = await workspaceAndConversation(ctx);
  const dir = mkdtempSync(join(tmpdir(), "fleet-im-http-"));
  ROOTS.push(dir);
  process.env.LARK_FX_LOG = join(dir, "calls.jsonl");
  const adapter = fakeAdapter();
  const feishu = createFeishuAdapter({
    dir,
    cli: createLarkCli({ command: process.execPath, prefix: [LARK_FIXTURE] }),
    fetch: fakeFetch(
      input.registration ?? [
        {},
        { device_code: "dc-1", verification_uri: "https://open.feishu.cn/page/launcher", user_code: "ABCD" },
        { code: 0, client_id: "cli_app1", client_secret: "sec-1", user_info: { open_id: "ou_owner", name: "张三", tenant_brand: "feishu" } },
      ],
    ),
    onlineAfterMs: 5,
  });
  const service = createImService({ agents: { manager: ctx.manager, dataDir: dir }, adapters: [adapter, feishu] });
  await service.start();
  const server = createFleetServer({ ...(input.withIm === false ? {} : { im: { service, feishu } }) });
  SERVERS.push(server);
  const base = await listen(server);
  return { base, ctx, conversationId: conversation.id, adapter, service, feishu };
}

describe("IM 路由", () => {
  it("通道列表：本机假通道与未配置的飞书", async () => {
    const fx = await rig();
    const response = await fetch(new URL("/api/im/channels", fx.base));
    const body = (await response.json()) as { ok: boolean; channels: Record<string, unknown>[] };
    expect(response.status).toBe(200);
    expect(body.ok).toBe(true);
    expect(body.channels).toHaveLength(2);
    expect(body.channels[0]).toMatchObject({ id: "fake", label: "Fake IM", state: "online", ownerId: "ou_owner" });
    expect(body.channels[1]).toMatchObject({ id: "feishu", label: "飞书", state: "unconfigured" });
    await fx.service.dispose();
  });

  it("配对 → 绑定列表 → 解绑", async () => {
    const fx = await rig();
    const created = await post(fx.base, "/api/im/bindings/create", { conversationId: fx.conversationId, channel: "fake" });
    expect(created.status).toBe(200);
    const ticket = json(created.text);
    expect(String(ticket.code)).toMatch(/^\d{6}$/);
    expect(typeof ticket.expiresAt).toBe("number");

    fx.adapter.emit(`pair ${String(ticket.code)}`);
    // 入站走每私聊串行链异步落盘，固定 sleep 在慢盘上会抢跑：轮询到绑定可见
    const deadline = Date.now() + 2000;
    let bindings: { bindings: Record<string, unknown>[] };
    do {
      bindings = (await (await fetch(new URL("/api/im/bindings", fx.base))).json()) as typeof bindings;
      if (bindings.bindings.length > 0) break;
      await new Promise((resolve) => setTimeout(resolve, 25));
    } while (Date.now() < deadline);
    expect(bindings.bindings).toMatchObject([{ channel: "fake", chatId: "oc_chat", conversationId: fx.conversationId, missing: false }]);

    expect((await post(fx.base, "/api/im/bindings/remove", { conversationId: fx.conversationId, channel: "fake" })).status).toBe(200);
    expect((await post(fx.base, "/api/im/bindings/remove", { conversationId: fx.conversationId, channel: "fake" })).status).toBe(404);
    expect((await post(fx.base, "/api/im/bindings/create", { conversationId: "missing", channel: "fake" })).status).toBe(404);
    expect((await post(fx.base, "/api/im/bindings/create", { conversationId: fx.conversationId, channel: "nope" })).status).toBe(404);
    await fx.service.dispose();
  });

  it("飞书扫码注册全回路：begin → poll → 通道上线 → 断开", async () => {
    const fx = await rig();
    const begun = await post(fx.base, "/api/im/feishu/register/begin", {});
    expect(begun.status).toBe(200);
    expect(json(begun.text).verificationUrl).toEqual(expect.stringContaining("user_code=ABCD"));
    expect(json(begun.text).intervalSec).toBe(5);

    const polled = await post(fx.base, "/api/im/feishu/register/poll", {});
    expect(json(polled.text).outcome).toMatchObject({ status: "completed", appId: "cli_app1", ownerName: "张三" });
    const channels = (await (await fetch(new URL("/api/im/channels", fx.base))).json()) as { channels: Record<string, unknown>[] };
    expect(channels.channels[1]).toMatchObject({ id: "feishu", ownerId: "ou_owner", ownerName: "张三", botName: "DSH Fleet" });

    const log = existsSync(process.env.LARK_FX_LOG ?? "")
      ? readFileSync(process.env.LARK_FX_LOG ?? "", "utf8")
          .split("\n")
          .filter(Boolean)
          .map((line) => JSON.parse(line) as { args: string[]; stdin: string })
      : [];
    expect(log.find((call) => call.args[1] === "add")?.stdin).toBe("sec-1\n");
    expect(log.every((call) => !call.args.join(" ").includes("sec-1"))).toBe(true);

    expect((await post(fx.base, "/api/im/feishu/disconnect", {})).status).toBe(200);
    const after = (await (await fetch(new URL("/api/im/channels", fx.base))).json()) as { channels: Record<string, unknown>[] };
    expect(after.channels[1]).toMatchObject({ id: "feishu", state: "unconfigured" });
    await fx.service.dispose();
  });

  it("没有进行中的注册时轮询：outcome 为 error；未接入 IM 时整组 503", async () => {
    const fx = await rig();
    const polled = await post(fx.base, "/api/im/feishu/register/poll", {});
    expect(json(polled.text).outcome).toMatchObject({ status: "error" });
    await fx.service.dispose();

    const bare = await rig({ withIm: false });
    expect((await post(bare.base, "/api/im/bindings/create", { conversationId: "x" })).status).toBe(503);
    expect((await fetch(new URL("/api/im/channels", bare.base))).status).toBe(503);
    await bare.service.dispose();
  });
});
