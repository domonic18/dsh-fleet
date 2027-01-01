#!/usr/bin/env node
// 假 lark-cli（WP2 单测用）：真实子进程、真实 stdio，把每次调用的 argv 与 stdin 记到 LARK_FX_LOG。
// LARK_FX_PROFILES：profile list 的输出；LARK_FX_EVENTS：event consume 原样吐出的 NDJSON；
// LARK_FX_EXIT_FIRST=1：第一次 consume 立刻退出（验退避重连），第二次起常驻。
import { appendFileSync, existsSync, readFileSync } from "node:fs";
import process from "node:process";
import { setInterval } from "node:timers";

const args = process.argv.slice(2);
const [command, sub] = args;
let stdin = "";
// event consume 是长驻进程且 stdin 保持打开（真实 lark-cli 把 stdin EOF 当退出信号），不能等读完再干活
if (!(command === "event" && sub === "consume")) {
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) stdin += chunk;
}

const logPath = process.env.LARK_FX_LOG ?? "";
const write = (text) => process.stdout.write(text);
if (logPath) appendFileSync(logPath, `${JSON.stringify({ args, stdin })}\n`);

function countCalls(predicate) {
  if (!logPath || !existsSync(logPath)) return 0;
  return readFileSync(logPath, "utf8")
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line))
    .filter(predicate).length;
}

function previousApiPosts() {
  return countCalls((entry) => entry.args[0] === "api" && entry.args[1] === "POST");
}

function previousCalls(command) {
  if (!logPath || !existsSync(logPath)) return 0;
  return readFileSync(logPath, "utf8")
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line))
    .filter((entry) => entry.args[0] === command).length;
}

if (command === "profile" && sub === "list") {
  write(process.env.LARK_FX_PROFILES ?? "[]");
} else if (command === "im" && sub === "+messages-send") {
  write(JSON.stringify({ code: 0, data: { messages_id: `om_fx${previousCalls("im")}` } }));
} else if (command === "api" && sub === "POST") {
  write(JSON.stringify({ code: 0, data: { chat_id: "oc_1", message_id: `om_fx${previousApiPosts()}` } }));
} else if (command === "api" && sub === "GET" && args.includes("/open-apis/bot/v3/info")) {
  if (process.env.LARK_FX_BOT_NAME) write(JSON.stringify({ code: 0, bot: { app_name: process.env.LARK_FX_BOT_NAME } }));
  else write('{"ok":true}\n');
} else if (command === "event" && sub === "consume") {
  process.on("SIGTERM", () => process.exit(0));
  write(process.env.LARK_FX_EVENTS ?? "");
  if (process.env.LARK_FX_EXIT_FIRST === "1" && previousCalls("event") <= 1) process.exit(1);
  setInterval(() => {}, 1000);
} else {
  write('{"ok":true}\n');
}
