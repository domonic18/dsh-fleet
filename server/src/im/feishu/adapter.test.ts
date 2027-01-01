import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it } from "vitest";
import type { InboundMessage } from "../types.js";
import { createFeishuAdapter } from "./adapter.js";
import type { FeishuAdapter } from "./adapter.js";
import { createLarkCli } from "./cli.js";
import { statusCard } from "./client.js";
import { readState } from "./state.js";

const FIXTURE = fileURLToPath(new URL("./lark-fixture.mjs", import.meta.url));
const ROOTS: string[] = [];

afterEach(() => {
  for (const key of Object.keys(process.env)) {
    if (key.startsWith("LARK_FX_")) delete process.env[key];
  }
  for (const root of ROOTS.splice(0)) rmSync(root, { recursive: true, force: true });
});

const OWNER_EVENT = {
  type: "im.message.receive_v1",
  event_id: "ev-1",
  message_id: "om_1",
  chat_id: "oc_1",
  chat_type: "p2p",
  sender_id: "ou_owner",
  message_type: "text",
  content: "修一下登录页",
};

interface Rig {
  adapter: FeishuAdapter;
  dir: string;
  messages: InboundMessage[];
  log(): { args: string[]; stdin: string }[];
  beginPoll(): Promise<unknown>;
}

function fakeFetch(responses: unknown[]): typeof globalThis.fetch {
  let index = 0;
  return (async (): Promise<Response> => {
    const body = responses[Math.min(index, responses.length - 1)];
    index += 1;
    return new Response(JSON.stringify(body), { status: 200 });
  }) as unknown as typeof globalThis.fetch;
}

const COMPLETED = {
  code: 0,
  client_id: "cli_app1",
  client_secret: "sec-1",
  user_info: { open_id: "ou_owner", name: "张三", tenant_name: "测试租户", tenant_brand: "feishu" },
};

function setup(input: { events?: unknown[]; profiles?: unknown[]; registration?: unknown[] } = {}): Rig {
  const dir = mkdtempSync(join(tmpdir(), "fleet-feishu-"));
  ROOTS.push(dir);
  process.env.LARK_FX_LOG = join(dir, "calls.jsonl");
  if (input.events !== undefined) process.env.LARK_FX_EVENTS = `${input.events.map((event) => JSON.stringify(event)).join("\n")}\n`;
  if (input.profiles !== undefined) process.env.LARK_FX_PROFILES = JSON.stringify(input.profiles);
  const adapter = createFeishuAdapter({
    dir,
    cli: createLarkCli({ command: process.execPath, prefix: [FIXTURE] }),
    fetch: fakeFetch(input.registration ?? [{}, { device_code: "dc-1", verification_uri: "https://open.feishu.cn/page/launcher", user_code: "ABCD" }, COMPLETED]),
    now: () => 1_700_000_000_000,
    onlineAfterMs: 5,
  });
  const messages: InboundMessage[] = [];
  return {
    adapter,
    dir,
    messages,
    log: () =>
      !existsSync(process.env.LARK_FX_LOG ?? "")
        ? []
        : readFileSync(process.env.LARK_FX_LOG ?? "", "utf8")
        .split("\n")
        .filter(Boolean)
        .map((line) => JSON.parse(line) as { args: string[]; stdin: string }),
    beginPoll: async () => {
      const begin = await adapter.beginRegister();
      expect(begin.verificationUrl).toContain("user_code=ABCD");
      return adapter.pollRegister();
    },
  };
}

async function until(predicate: () => boolean, timeoutMs = 5000): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (!predicate()) {
    if (Date.now() > deadline) throw new Error("条件未在限时内满足");
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

describe("飞书适配器", () => {
  it("未连接：状态 unconfigured，start 不拉消费进程", async () => {
    const fx = setup();
    await fx.adapter.start(() => undefined);
    expect(fx.adapter.status()).toEqual({ state: "unconfigured" });
    expect(fx.log()).toEqual([]);
    await fx.adapter.stop();
  });

  it("扫码完成：密钥只走 stdin，状态文件不含密钥，所有者与机器人名进状态", async () => {
    const fx = setup();
    const outcome = await fx.beginPoll();
    expect(outcome).toMatchObject({ status: "completed", appId: "cli_app1", ownerName: "张三", tenantName: "测试租户", botName: "DSH Fleet" });

    const calls = fx.log();
    const add = calls.find((call) => call.args[1] === "add");
    expect(add?.args).toEqual(["profile", "add", "--name", "fleet-cli_app1", "--app-id", "cli_app1", "--app-secret-stdin", "--brand", "feishu"]);
    expect(add?.stdin).toBe("sec-1\n");
    expect(fx.log().some((call) => call.args.includes("--use"))).toBe(false);

    const state = readState(fx.dir);
    expect(state).toMatchObject({ appId: "cli_app1", profileName: "fleet-cli_app1", ownerOpenId: "ou_owner", ownerName: "张三", botName: "DSH Fleet" });
    expect(readFileSync(join(fx.dir, "feishu.json"), "utf8")).not.toContain("sec-1");
    expect(fx.adapter.status()).toMatchObject({ ownerId: "ou_owner", ownerName: "张三", botName: "DSH Fleet" });
    await fx.adapter.stop();
  });

  it("扫码选择已有机器人：用 bot/v3/info 查真实应用名，查询不到时回落默认名", async () => {
    process.env.LARK_FX_BOT_NAME = "我原有的机器人";
    const fx = setup();
    const outcome = await fx.beginPoll() as { botName?: string };
    expect(outcome.botName).toBe("我原有的机器人");
    expect(readState(fx.dir)?.botName).toBe("我原有的机器人");
    expect(fx.log().some((call) => call.args[0] === "api" && call.args[1] === "GET" && call.args.includes("/open-apis/bot/v3/info"))).toBe(true);
    await fx.adapter.stop();
  });

  it("出站：状态消息先发后改，审批渲染成编号选项", async () => {
    const fx = setup();
    await fx.beginPoll();
    const handle = await fx.adapter.postStatus("oc_1", "已收到，正在处理…");
    await handle.update("正在执行 Bash：npm test");
    await handle.close("已完成 · 1 秒");
    await fx.adapter.postAnswer("oc_1", "修好了");
    await fx.adapter.postPrompt("oc_1", { kind: "approval", title: "命令执行审批", options: [{ id: "allow", label: "允许" }] });
    await fx.adapter.postNotice("oc_1", "已排队");

    const calls = fx.log();
    const sends = calls.filter((call) => call.args[1] === "+messages-send");
    expect(sends).toHaveLength(3);
    const post = calls.find((call) => call.args[0] === "api" && call.args[1] === "POST");
    expect(post?.args).toContain("/open-apis/im/v1/messages");
    expect(post?.args).toContain(JSON.stringify({ receive_id_type: "chat_id" }));
    expect(JSON.parse(post?.stdin ?? "{}")).toEqual({ receive_id: "oc_1", msg_type: "interactive", content: statusCard("已收到，正在处理…") });
    const patches = calls.filter((call) => call.args[0] === "api" && call.args[1] === "PATCH");
    expect(patches).toHaveLength(2);
    expect(patches[0]?.args[2]).toBe("/open-apis/im/v1/messages/om_fx1");
    expect(JSON.parse(patches[0]?.stdin ?? "{}")).toEqual({ content: statusCard("正在执行 Bash：npm test") });
    expect(JSON.parse(patches[1]?.stdin ?? "{}")).toEqual({ content: statusCard("已完成 · 1 秒") });
    expect(sends[1]?.args).toContain(`--text=【审批】命令执行审批\n1. 允许\n回复编号应答，或发送「停止」结束回合。`);
    await fx.adapter.stop();
  });

  it("入站：所有者的消息补上扫码人姓名，其他人不补", async () => {
    const fx = setup({ events: [OWNER_EVENT, { ...OWNER_EVENT, event_id: "ev-2", sender_id: "ou_other" }] });
    await fx.adapter.start((message) => fx.messages.push(message));
    await fx.beginPoll();
    await until(() => fx.messages.length === 2);
    expect(fx.messages[0]).toMatchObject({ chatId: "oc_1", senderId: "ou_owner", senderName: "张三", text: "修一下登录页", type: "text" });
    expect(fx.messages[1]?.senderName).toBeUndefined();
    await until(() => fx.adapter.status().state === "online");
    await fx.adapter.stop();
  });

  it("重启：按状态文件自动恢复消费", async () => {
    const fx = setup();
    await fx.beginPoll();
    await fx.adapter.stop();

    const second = createFeishuAdapter({ dir: fx.dir, cli: createLarkCli({ command: process.execPath, prefix: [FIXTURE] }), onlineAfterMs: 5 });
    const messages: InboundMessage[] = [];
    await second.start((message) => messages.push(message));
    expect(second.status()).toMatchObject({ ownerId: "ou_owner", ownerName: "张三" });
    await until(() => second.status().state === "online");
    await second.stop();
  });

  it("断开：停总线、移除自己的 profile、删状态文件", async () => {
    const fx = setup();
    await fx.adapter.start(() => undefined);
    await fx.beginPoll();
    await fx.adapter.disconnect();
    const calls = fx.log();
    expect(calls.some((call) => call.args[0] === "event" && call.args[1] === "stop")).toBe(true);
    expect(calls.some((call) => call.args[0] === "profile" && call.args[1] === "remove" && call.args[2] === "fleet-cli_app1")).toBe(true);
    expect(readState(fx.dir)).toBeUndefined();
    expect(fx.adapter.status()).toEqual({ state: "unconfigured" });
  });

  it("扫码结果缺所有者 open_id：报错且不写状态", async () => {
    const fx = setup({ registration: [{}, { device_code: "dc-1", verification_uri: "https://x.test/launcher", user_code: "ABCD" }, { code: 0, client_id: "cli_app1", client_secret: "sec-1" }] });
    expect(await fx.beginPoll()).toMatchObject({ status: "error", message: expect.stringContaining("open_id") });
    expect(readState(fx.dir)).toBeUndefined();
  });

  it("没有进行中的注册时轮询：直接报错", async () => {
    const fx = setup();
    expect(await fx.adapter.pollRegister()).toMatchObject({ status: "error" });
  });
});
