import { createCommandVersionProbe } from "../probe/command-version.js";
import type { CommandVersionOptions } from "../probe/command-version.js";
import { kindSpec } from "./kinds.js";
import type { AgentEntry } from "./types.js";

// 是否探测由 kinds.ts 的 versionProbe 决定（只有 claude / codex 的 --version 输出可识别）
export interface VersionProbe {
  version(entry: AgentEntry): Promise<string>;
}

export type VersionProbeOptions = CommandVersionOptions;

export function createVersionProbe(options: VersionProbeOptions = {}): VersionProbe {
  const probe = createCommandVersionProbe(options);
  return {
    version: (entry) =>
      kindSpec(entry.kind).versionProbe ? probe.version(entry.command) : Promise.reject(new Error("该 Agent 类型不探测版本")),
  };
}
