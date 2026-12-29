import { createCommandVersionProbe } from "../probe/command-version.js";
import type { CommandVersionOptions } from "../probe/command-version.js";
import type { AgentEntry, AgentKind } from "./types.js";

// 只有 claude / codex 的 --version 输出可识别；自定义与 ACP 条目不探测不显示
const VERSION_PROBE_KINDS: ReadonlySet<AgentKind> = new Set(["claude-code", "codex"]);

export interface VersionProbe {
  version(entry: AgentEntry): Promise<string>;
}

export type VersionProbeOptions = CommandVersionOptions;

export function createVersionProbe(options: VersionProbeOptions = {}): VersionProbe {
  const probe = createCommandVersionProbe(options);
  return {
    version: (entry) =>
      VERSION_PROBE_KINDS.has(entry.kind) ? probe.version(entry.command) : Promise.reject(new Error("该 Agent 类型不探测版本")),
  };
}
