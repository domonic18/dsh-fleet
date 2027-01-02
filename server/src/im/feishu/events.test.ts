import { EventEmitter } from "node:events";
import { PassThrough } from "node:stream";
import type { ChildProcess } from "node:child_process";
import { describe, expect, it, vi } from "vitest";
import type { InboundMessage } from "../types.js";
import type { LarkCli } from "./cli.js";
import { createEventConsumer, parseInboundEvent } from "./events.js";
import type { EventConsumerOptions } from "./events.js";
import { waitUntil } from "../../testing/wait-until.js";

interface FakeChild extends ChildProcess {
  stdout: PassThrough;
  stderr: PassThrough;
}

function fakeChild(): FakeChild {
  const child = new EventEmitter() as unknown as FakeChild;
  Object.assign(child, {
    stdout: new PassThrough(),
    stderr: new PassThrough(),
    stdin: null,
    exitCode: null,
    signalCode: null,
    kill: vi.fn((signal: NodeJS.Signals = "SIGTERM") => {
      Object.assign(child, { signalCode: signal });
      child.emit("close", null, signal);
      return true;
    }),
  });
  return child;
}

function rig(options: Partial<EventConsumerOptions> = {}): {
  children: FakeChild[];
  spawns: string[][];
  messages: InboundMessage[];
  states: [string, string | undefined][];
  runs: string[][];
  consumer: ReturnType<typeof createEventConsumer>;
} {
  const children: FakeChild[] = [];
  const spawns: string[][] = [];
  const messages: InboundMessage[] = [];
  const states: [string, string | undefined][] = [];
  const runs: string[][] = [];
  const cli = {
    spawn: vi.fn((args: string[]) => {
      spawns.push(args);
      const child = fakeChild();
      children.push(child);
      return child;
    }),
    run: vi.fn(async (args: string[]) => {
      runs.push(args);
      return { code: 0, stdout: "", stderr: "" };
    }),
  } as unknown as LarkCli;
  const consumer = createEventConsumer({
    cli,
    profile: "fleet-cli_app1",
    appId: "cli_app1",
    onMessage: (message) => messages.push(message),
    onState: (state, detail) => states.push([state, detail]),
    onlineAfterMs: 5,
    random: () => 0,
    ...options,
  });
  return { children, spawns, messages, states, runs, consumer };
}

const sleep = (ms: number): Promise<void> =>
  new Promise((resolve) => {
    setTimeout(resolve, ms);
  });

const EVENT = {
  type: "im.message.receive_v1",
  event_id: "ev-1",
  message_id: "om_1",
  chat_id: "oc_1",
  chat_type: "p2p",
  sender_id: "ou_owner",
  message_type: "text",
  content: "修一下登录页",
  create_time: "1",
  timestamp: "1",
};

describe("事件 NDJSON 投影", () => {
  it("映射成通道无关的入站消息，event_id 作去重键", () => {
    expect(parseInboundEvent(EVENT)).toEqual({
      key: "ev-1",
      message: { chatId: "oc_1", chatType: "p2p", senderId: "ou_owner", messageId: "om_1", text: "修一下登录页", type: "text" },
    });
    expect(parseInboundEvent({ ...EVENT, chat_type: "group" })?.message.chatType).toBe("group");
    expect(parseInboundEvent({ ...EVENT, event_id: undefined, message_type: "image" })).toMatchObject({ key: "om_1", message: { type: "image" } });
    expect(parseInboundEvent({ ...EVENT, message_id: undefined, id: "om_legacy" })?.message.messageId).toBe("om_legacy");
    expect(parseInboundEvent({ ...EVENT, message_id: undefined, id: undefined })).toBeUndefined();
    expect(parseInboundEvent({ ...EVENT, sender_id: undefined })).toBeUndefined();
    expect(parseInboundEvent("junk")).toBeUndefined();
    expect(parseInboundEvent(null)).toBeUndefined();
  });
});

describe("事件消费子进程", () => {
  it("逐行解析，跨块拼行，event_id 去重，存活过宽限才 online", async () => {
    const fx = rig();
    fx.consumer.start();
    expect(fx.states[0]).toEqual(["connecting", undefined]);
    expect(fx.children.length).toBe(1);
    expect(fx.spawns[0]).toEqual(["event", "consume", "im.message.receive_v1", "--as", "bot", "--profile=fleet-cli_app1", "--quiet"]);
    const child = fx.children[0];
    if (child === undefined) throw new Error("未拉起消费进程");
    const line = `${JSON.stringify(EVENT)}\n`;
    child.stdout.write(line.slice(0, 20));
    child.stdout.write(line.slice(20));
    child.stdout.write(`${line}not-json\n`);
    await waitUntil(() => fx.messages.length === 1 && fx.states.some(([state]) => state === "online"), { description: '消费到入站消息并上线' });
    expect(fx.messages).toHaveLength(1);
    expect(fx.messages[0]?.text).toBe("修一下登录页");
    expect(fx.states.some(([state]) => state === "online")).toBe(true);
    await fx.consumer.stop();
  });

  it("进程退出后按退避重连", async () => {
    const fx = rig();
    fx.consumer.start();
    fx.children[0]?.emit("close", 1, null);
    expect(fx.states.some(([state]) => state === "error")).toBe(true);
    await waitUntil(() => fx.children.length === 2, { timeoutMs: 3000, description: '按首次退避拉起第二个子进程' });
    expect(fx.children).toHaveLength(2);
    await fx.consumer.stop();
  }, 10_000);

  it("stop：杀掉子进程并停掉本 app 的总线，停止后不再重连", async () => {
    const fx = rig();
    fx.consumer.start();
    const child = fx.children[0];
    await fx.consumer.stop();
    expect(child?.kill).toHaveBeenCalledWith("SIGTERM");
    expect(fx.runs).toEqual([["event", "stop", "--app-id=cli_app1"]]);
    await sleep(50);
    expect(fx.children).toHaveLength(1);
  });

  it("spawn 抛错（如 lark-cli 不存在）→ error 状态并按退避重试", async () => {
    const cli = {
      spawn: () => {
        throw new Error("spawn lark-cli ENOENT");
      },
      run: async () => ({ code: 0, stdout: "", stderr: "" }),
    } as unknown as LarkCli;
    const states: [string, string | undefined][] = [];
    const consumer = createEventConsumer({
      cli,
      profile: "p",
      appId: "a",
      onMessage: () => undefined,
      onState: (state, detail) => states.push([state, detail]),
      onlineAfterMs: 5,
      random: () => 0,
    });
    consumer.start();
    expect(states).toEqual([
      ["connecting", undefined],
      ["error", "spawn lark-cli ENOENT"],
    ]);
    await consumer.stop();
  });
});
