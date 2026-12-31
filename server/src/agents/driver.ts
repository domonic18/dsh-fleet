import { spawn } from "node:child_process";
import { AGENT_KILL_GRACE_MS } from "../shared/process.js";
import type { ChildProcess } from "node:child_process";
import type { AgentEntry, AgentKind, ConversationRecord, DeltaField, Driver, DriverExitInfo, MetaPatch, Protocol, ProtocolHooks, ProtocolStartOptions, TranscriptEvent } from "./types.js";
import { buildDriverArgs } from "./args.js";
import { kindSpec } from "./kinds.js";
import type { ProtocolFamily } from "./kinds.js";
import { createLineBuffer } from "./line-buffer.js";
import { createAcpProtocol } from "./protocol/acp.js";
import { createClaudeStreamProtocol } from "./protocol/claude-stream.js";
import { createCodexProtocol } from "./protocol/codex-app-server.js";

const STDERR_TAIL = 4000;

export interface RuntimeHooks {
  emit(event: TranscriptEvent): void;
  delta(itemId: string, field: DeltaField, delta: string): void;
  meta(patch: MetaPatch): void;
}

export interface DriverStartInput {
  entry: AgentEntry;
  conversation: ConversationRecord;
  cwd: string;
  hooks: RuntimeHooks;
  onExit(info: DriverExitInfo): void;
  // 工作区之外允许 CLI 访问的目录（附件暂存目录），按 kind 取舍见 buildDriverArgs
  extraDirs?: string[];
}

// 协议家族 → 编解码器（Record 保证每个家族都有实现；kind 与家族的映射在 kinds.ts）
const PROTOCOLS: Record<ProtocolFamily, (hooks: ProtocolHooks) => Protocol> = {
  "claude-stream": createClaudeStreamProtocol,
  "codex-app-server": createCodexProtocol,
  acp: createAcpProtocol,
};

function createProtocol(kind: AgentKind, hooks: ProtocolHooks): Protocol {
  return PROTOCOLS[kindSpec(kind).protocol](hooks);
}

export function startDriver(input: DriverStartInput): Driver {
  const { entry, conversation, cwd, hooks, onExit, extraDirs } = input;
  const kind = conversation.kind;
  let child: ChildProcess | undefined;
  let finished = false;
  let stderrTail = "";

  function writeLine(line: string): void {
    if (child === undefined || child.stdin === null || child.stdin.destroyed) return;
    try {
      child.stdin.write(`${line}\n`);
    } catch {
      /* stdin 已关闭 */
    }
  }

  const protocol = createProtocol(kind, { ...hooks, write: writeLine });
  const driver: Driver = { protocol, dispose: () => {} };

  const lines = createLineBuffer((line) => {
    try {
      protocol.handleLine(line);
    } catch {
      /* 坏行跳过 */
    }
  });

  function finish(info: DriverExitInfo): void {
    if (finished) return;
    finished = true;
    const tail = stderrTail.trim();
    try {
      onExit(tail.length > 0 ? { ...info, stderrTail: tail } : info);
    } catch {
      /* 收尾失败不崩宿主 */
    }
  }

  try {
    // 凭据与环境变量由子进程原样继承(cc-switch 经 HOME/env 生效)，不注入、不改写
    child = spawn(entry.command, buildDriverArgs(kind, entry, conversation, { extraDirs: extraDirs ?? [] }), {
      cwd,
      env: process.env,
      stdio: ["pipe", "pipe", "pipe"],
    });
  } catch (error) {
    finish({ code: null, signal: null, error: error as Error });
    return driver;
  }

  const proc = child;
  if (proc.stdout !== null) {
    proc.stdout.setEncoding("utf8");
    proc.stdout.on("data", (chunk: string) => lines.push(chunk));
  }
  if (proc.stderr !== null) {
    proc.stderr.setEncoding("utf8");
    proc.stderr.on("data", (chunk: string) => {
      stderrTail = `${stderrTail}${chunk}`.slice(-STDERR_TAIL);
    });
  }
  proc.once("error", (error) => finish({ code: null, signal: null, error }));
  proc.once("close", (code, signal) => {
    lines.flush();
    finish({ code, signal });
  });

  driver.dispose = () => {
    try {
      proc.stdin?.end();
    } catch {
      /* ignore */
    }
    if (finished || proc.exitCode !== null || proc.signalCode !== null) return;
    try {
      proc.kill("SIGTERM");
    } catch {
      /* ignore */
    }
    const timer = setTimeout(() => {
      if (!finished) {
        try {
          proc.kill("SIGKILL");
        } catch {
          /* ignore */
        }
      }
    }, AGENT_KILL_GRACE_MS);
    timer.unref();
  };

  const startOptions: ProtocolStartOptions = { cwd };
  if (conversation.model !== undefined) startOptions.model = conversation.model;
  if (conversation.permissionMode !== undefined) startOptions.permissionMode = conversation.permissionMode;
  if (conversation.effort !== undefined) startOptions.effort = conversation.effort;
  if (conversation.agentSessionRef !== undefined) startOptions.sessionRef = conversation.agentSessionRef;
  protocol.start(startOptions);
  return driver;
}
