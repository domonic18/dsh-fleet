#!/usr/bin/env node
// 假 Agent（driver 单测用）：真实子进程、真实 stdio，模拟 claude-stream / ACP 的最小应答。
// normal：拆包写 init（一行拆两次）+ 坏行 + assistant + result；
// tail：result 行不带换行就退出（靠 driver 收尾 flush 落出 turn-end）；
// stubborn：忽略 SIGTERM 也不理 stdin 关闭（验 kill 宽限后 SIGKILL）；acp：JSON-RPC 握手 + 一轮回复。
import process from "node:process";
import { createInterface } from "node:readline";
import { setInterval, setTimeout } from "node:timers";

const mode = process.argv.slice(2).find((arg) => arg === "tail" || arg === "stubborn" || arg === "acp") ?? "normal";
const write = (chunk) => process.stdout.write(chunk);

if (mode === "stubborn") {
  process.on("SIGTERM", () => {});
  setInterval(() => {}, 1000);
} else {
  // 守规矩的 Agent：收到 SIGTERM 自己正常退出（dispose 的收尾路径）
  process.on("SIGTERM", () => process.exit(0));
}
if (mode === "normal") process.stderr.write("fixture stderr warning\n");

const SESSION = "fx-session-1";

function claudeReply() {
  if (mode === "tail") {
    process.stdout.write(JSON.stringify({ type: "result", subtype: "success", session_id: SESSION }), () => process.exit(0));
    return;
  }
  const init = JSON.stringify({ type: "system", subtype: "init", session_id: SESSION, model: "fx-model" });
  write(init.slice(0, 12));
  setTimeout(() => {
    write(`${init.slice(12)}\nnot-json\n`);
    const assistant = JSON.stringify({
      type: "assistant",
      session_id: SESSION,
      message: { id: "msg_1", model: "fx-model", content: [{ type: "text", text: "pong" }] },
    });
    const result = JSON.stringify({
      type: "result",
      subtype: "success",
      session_id: SESSION,
      duration_ms: 1200,
      total_cost_usd: 0.5,
      usage: { input_tokens: 10, output_tokens: 5 },
    });
    write(`${assistant}\n${result}\n`);
  }, 15);
}

function acpReply(message) {
  const respond = (result) => write(`${JSON.stringify({ jsonrpc: "2.0", id: message.id, result })}\n`);
  if (message.method === "initialize") return respond({});
  if (message.method === "session/new") return respond({ sessionId: "acp-fx-1" });
  if (message.method === "session/set_mode") return respond({});
  if (message.method === "session/prompt") {
    write(
      `${JSON.stringify({
        jsonrpc: "2.0",
        method: "session/update",
        params: { update: { sessionUpdate: "agent_message_chunk", content: { type: "text", text: "pong" } } },
      })}\n`,
    );
    return respond({ stopReason: "end_turn" });
  }
  return write(`${JSON.stringify({ jsonrpc: "2.0", id: message.id ?? null, error: { code: -32601, message: "method not supported" } })}\n`);
}

const extracted = createInterface({ input: process.stdin });
extracted.on("line", (line) => {
  let message;
  try {
    message = JSON.parse(line);
  } catch {
    return;
  }
  if (mode === "acp") {
    acpReply(message);
    return;
  }
  if (message.type === "user") claudeReply();
});
if (mode !== "stubborn") extracted.on("close", () => process.exit(0));
