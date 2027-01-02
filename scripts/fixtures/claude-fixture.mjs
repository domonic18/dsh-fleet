#!/usr/bin/env node
// 模拟 claude stream-json 的假 Agent（只锚 docs/arch/01 §13 的协议事实，不追求以假乱真）。
// normal：收到 user 消息回一轮 init + 流式块 + assistant + result；stubborn：只回半截就挂起，且忽略 interrupt；
// approve：先发 can_use_tool 审批请求，等 control_response 后按 allow/deny 回流式文本收尾。
import { appendFileSync } from "node:fs";
import process from "node:process";
import { createInterface } from "node:readline";

const mode = process.argv[2] === "stubborn" || process.argv[2] === "approve" ? process.argv[2] : "normal";
const stateDir = process.env.FAKE_CLAUDE_DIR;

function log(line) {
  if (typeof stateDir === "string" && stateDir.length > 0) appendFileSync(`${stateDir}/spawns.jsonl`, `${line}\n`);
}

log(JSON.stringify({ pid: process.pid, argv: process.argv.slice(2) }));

const SESSION = "fake-session-1";
let turn = 0;
let pendingText = "";

function emit(message) {
  process.stdout.write(`${JSON.stringify(message)}\n`);
}

function streamStart(reply) {
  emit({ type: "stream_event", event: { type: "message_start", message: { id: `msg_${String(turn)}` } } });
  emit({ type: "stream_event", event: { type: "content_block_start", index: 0, content_block: { type: "text", text: "" } } });
  const mid = Math.ceil(reply.length / 2);
  emit({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: reply.slice(0, mid) } } });
  return reply.slice(mid);
}

function finishTurn(replyTail, reply) {
  emit({ type: "stream_event", event: { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: replyTail } } });
  emit({ type: "stream_event", event: { type: "content_block_stop", index: 0 } });
  emit({ type: "assistant", session_id: SESSION, message: { id: `msg_${String(turn)}`, model: "fake-claude-1", content: [{ type: "text", text: reply }] } });
  emit({
    type: "result",
    subtype: "success",
    session_id: SESSION,
    duration_ms: 1200,
    total_cost_usd: 0.004,
    usage: { input_tokens: 100, output_tokens: 20, cache_read_input_tokens: 30, cache_creation_input_tokens: 10 },
  });
}

function startTurn() {
  turn += 1;
  if (turn === 1) emit({ type: "system", subtype: "init", session_id: SESSION, model: "fake-claude-1" });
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
    const content = Array.isArray(message.message?.content) ? message.message.content : [];
    if (content.some((block) => block?.type !== "text")) log(JSON.stringify({ pid: process.pid, content }));
    const text = String(content[0]?.text ?? "");
    startTurn();
    if (mode === "approve") {
      pendingText = text;
      emit({
        type: "control_request",
        request_id: `approval-${String(turn)}`,
        request: { subtype: "can_use_tool", tool_name: "Bash", display_name: "Bash", description: "假 Agent 请求执行命令", input: { command: `echo ${text}` } },
      });
      return;
    }
    const reply = `回声：${text}`;
    const replyTail = streamStart(reply);
    if (mode === "stubborn") return;
    finishTurn(replyTail, reply);
    return;
  }
  if (message.type === "control_response" && mode === "approve") {
    const allowed = message.response?.response?.behavior === "allow";
    const reply = allowed ? `已批准：${pendingText}` : `已拒绝：${pendingText}`;
    finishTurn(streamStart(reply), reply);
    return;
  }
  if (message.type === "control_request" && message.request?.subtype === "interrupt") {
    if (mode === "stubborn") return;
    emit({ type: "result", subtype: "success", session_id: SESSION });
  }
});
lines.on("close", () => process.exit(0));
