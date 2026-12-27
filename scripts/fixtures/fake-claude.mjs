#!/usr/bin/env node
// 模拟 claude stream-json 的假 Agent（只锚 docs/arch/01 §13 的协议事实，不追求以假乱真）。
// normal：收到 user 消息回一轮 init + 流式块 + assistant + result；stubborn：只回半截就挂起，且忽略 interrupt。
import { appendFileSync } from "node:fs";
import process from "node:process";
import { createInterface } from "node:readline";

const mode = process.argv[2] === "stubborn" ? "stubborn" : "normal";
const stateDir = process.env.FAKE_CLAUDE_DIR;

function log(line) {
  if (typeof stateDir === "string" && stateDir.length > 0) appendFileSync(`${stateDir}/spawns.jsonl`, `${line}\n`);
}

log(JSON.stringify({ pid: process.pid, argv: process.argv.slice(2) }));

const SESSION = "fake-session-1";
let turn = 0;

function emit(message) {
  process.stdout.write(`${JSON.stringify(message)}\n`);
}

function startTurn(text) {
  turn += 1;
  if (turn === 1) emit({ type: "system", subtype: "init", session_id: SESSION, model: "fake-claude-1" });
  const reply = `回声：${text}`;
  emit({ type: "stream_event", event: { type: "message_start", message: { id: `msg_${String(turn)}` } } });
  emit({ type: "stream_event", event: { type: "content_block_start", index: 0, content_block: { type: "text", text: "" } } });
  const mid = Math.ceil(reply.length / 2);
  emit({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: reply.slice(0, mid) } } });
  return reply.slice(mid);
}

function finishTurn(replyTail, text) {
  emit({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: replyTail } } });
  emit({ type: "stream_event", event: { type: "content_block_stop", index: 0 } });
  emit({ type: "assistant", session_id: SESSION, message: { id: `msg_${String(turn)}`, model: "fake-claude-1", content: [{ type: "text", text: `回声：${text}` }] } });
  emit({ type: "result", subtype: "success", session_id: SESSION });
}

const lines = createInterface({ input: process.stdin });
lines.on("line", (line) => {
  let message;
  try {
    message = JSON.parse(line);
  } catch {
    return;
  }
  if (message.type === "user") {
    const text = String(message.message?.content?.[0]?.text ?? "");
    const replyTail = startTurn(text);
    if (mode === "stubborn") return;
    finishTurn(replyTail, text);
    return;
  }
  if (message.type === "control_request" && message.request?.subtype === "interrupt") {
    if (mode === "stubborn") return;
    emit({ type: "result", subtype: "success", session_id: SESSION });
  }
});
lines.on("close", () => process.exit(0));
