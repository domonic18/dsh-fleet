import type { ChildProcess } from "node:child_process";
import { createLineBuffer } from "../../agents/line-buffer.js";
import { reconnectBackoffMs } from "../../shared/backoff.js";
import { SHORT_KILL_GRACE_MS } from "../../shared/process.js";
import type { InboundMessage } from "../types.js";
import type { LarkCli } from "./cli.js";
import { createDedupe } from "./dedupe.js";

const ONLINE_AFTER_MS = 3000;
const JITTER_MS = 1000;
const MAX_STDERR = 2000;

export type ConsumerState = "connecting" | "online" | "error";

export interface EventConsumerOptions {
  cli: LarkCli;
  profile: string;
  appId: string;
  onMessage(message: InboundMessage): void;
  onState(state: ConsumerState, detail?: string): void;
  warn?(text: string): void;
  random?(): number;
  onlineAfterMs?: number;
}

export interface EventConsumer {
  start(): void;
  stop(): Promise<void>;
}

// lark-cli 的 NDJSON 投影（event schema 实测）：chat_id / chat_type / content / message_id / sender_id /
// message_type / event_id；没有 thread_id 与 mentions，所以第一版只做私聊
export function parseInboundEvent(raw: unknown): { message: InboundMessage; key: string } | undefined {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) return undefined;
  const record = raw as Record<string, unknown>;
  const str = (value: unknown): string | undefined => (typeof value === "string" && value.length > 0 ? value : undefined);
  const chatId = str(record.chat_id);
  const senderId = str(record.sender_id);
  const messageId = str(record.message_id) ?? str(record.id);
  if (chatId === undefined || senderId === undefined || messageId === undefined) return undefined;
  const messageType = str(record.message_type);
  return {
    key: str(record.event_id) ?? messageId,
    message: {
      chatId,
      chatType: record.chat_type === "group" ? "group" : "p2p",
      senderId,
      messageId,
      text: typeof record.content === "string" ? record.content : "",
      ...(messageType === undefined ? {} : { type: messageType }),
    },
  };
}

// 每 app 一条出站消费子进程：全出站，不需要公网端口。退出后按退避重连，存活过 ONLINE_AFTER_MS 才算在线
export function createEventConsumer(options: EventConsumerOptions): EventConsumer {
  const dedupe = createDedupe();
  const random = options.random ?? Math.random;
  let stopped = false;
  let child: ChildProcess | undefined;
  let retry: NodeJS.Timeout | undefined;
  let online: NodeJS.Timeout | undefined;
  let attempts = 0;

  function schedule(detail: string): void {
    if (stopped) return;
    attempts += 1;
    options.onState("error", detail);
    const delay = reconnectBackoffMs(attempts) + Math.floor(random() * JITTER_MS);
    retry = setTimeout(() => {
      retry = undefined;
      launch();
    }, delay);
    retry.unref();
  }

  function launch(): void {
    if (stopped) return;
    options.onState("connecting");
    let proc: ChildProcess;
    try {
      proc = options.cli.spawn(["event", "consume", "im.message.receive_v1", "--as", "bot", `--profile=${options.profile}`, "--quiet"]);
    } catch (error) {
      schedule(error instanceof Error ? error.message : String(error));
      return;
    }
    child = proc;
    let stderr = "";
    let settled = false;
    const buffer = createLineBuffer((line) => {
      let raw: unknown;
      try {
        raw = JSON.parse(line);
      } catch {
        options.warn?.("lark-cli 事件行不是 JSON，已跳过");
        return;
      }
      const parsed = parseInboundEvent(raw);
      if (parsed === undefined || !dedupe.isNew(parsed.key)) return;
      options.onMessage(parsed.message);
    });
    proc.stdout?.setEncoding("utf8");
    proc.stdout?.on("data", (chunk: string) => buffer.push(chunk));
    proc.stderr?.setEncoding("utf8");
    proc.stderr?.on("data", (chunk: string) => {
      stderr = (stderr + chunk).slice(-MAX_STDERR);
    });
    const finish = (detail: string): void => {
      if (settled) return;
      settled = true;
      if (online !== undefined) clearTimeout(online);
      if (child === proc) child = undefined;
      schedule(detail);
    };
    proc.on("error", (error) => finish(error.message));
    proc.on("close", (code, signal) => {
      buffer.flush();
      const reason = `消费进程退出（code=${String(code)} signal=${String(signal)}）`;
      const tail = stderr.trim().split(/\r?\n/)[0];
      finish(tail !== undefined && tail.length > 0 ? `${reason}：${tail.slice(0, 200)}` : reason);
    });
    online = setTimeout(() => {
      if (stopped || child !== proc) return;
      attempts = 0;
      options.onState("online");
    }, options.onlineAfterMs ?? ONLINE_AFTER_MS);
    online.unref();
  }

  return {
    start() {
      stopped = false;
      launch();
    },
    async stop() {
      stopped = true;
      if (retry !== undefined) clearTimeout(retry);
      if (online !== undefined) clearTimeout(online);
      const proc = child;
      child = undefined;
      if (proc !== undefined) {
        proc.kill("SIGTERM");
        setTimeout(() => {
          if (proc.exitCode === null && proc.signalCode === null) proc.kill("SIGKILL");
        }, SHORT_KILL_GRACE_MS).unref();
      }
      // 本 app 的事件总线是 fleet 拉起的：没人消费了就停；还有别的消费者时 lark-cli 会拒绝，忽略其结果
      await options.cli.run(["event", "stop", `--app-id=${options.appId}`]);
    },
  };
}
