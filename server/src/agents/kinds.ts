import type { AgentKind } from "./types.js";

// 协议家族决定驱动用哪套协议编解码与启动参数骨架
export type ProtocolFamily = "claude-stream" | "codex-app-server" | "acp";
export type ModelSource = "none" | "static" | "probe";

export interface AgentKindSpec {
  label: string;
  protocol: ProtocolFamily;
  // none：驱动不消费 model 恒为空；static：只用条目自带 models；probe：动态探测失败回退静态目录
  models: ModelSource;
  // false：带附件发消息直接拒绝（codex v1）
  attachments: boolean;
  // 是否用 `<command> --version` 探测并展示版本
  versionProbe: boolean;
  // 配置条目不写 command 时的默认启动命令
  defaultCommand?: string;
  permissionModes: readonly string[];
  efforts: readonly string[];
  // IM 远程入口权限约束：forbiddenModes 禁止绑定/发送（跳过审批的危险档），safeMode 是「跟随 Agent 默认」绑定时的显式安全落点
  imPolicy: { forbiddenModes: readonly string[]; safeMode?: string };
  // claude-stream 家族的 CLI 开关：--permission-prompt-tool stdio 与 --add-dir（附件暂存目录）
  streamFlags?: { permissionPromptTool: boolean; extraDirs: boolean };
}

// kind 表是接入新 Agent 类型的唯一入口：加了 AgentKind 联合成员这里缺项会编译报错
export const AGENT_KIND_SPECS: Record<AgentKind, AgentKindSpec> = {
  "claude-code": {
    label: "Claude Code",
    protocol: "claude-stream",
    models: "static",
    attachments: true,
    versionProbe: true,
    defaultCommand: "claude",
    permissionModes: ["default", "acceptEdits", "plan", "bypassPermissions"],
    imPolicy: { forbiddenModes: ["bypassPermissions"], safeMode: "default" },
    // 思考深度：claude CLI `--effort` 实证五档
    efforts: ["low", "medium", "high", "xhigh", "max"],
    streamFlags: { permissionPromptTool: true, extraDirs: true },
  },
  codex: {
    label: "Codex",
    protocol: "codex-app-server",
    models: "probe",
    attachments: false,
    versionProbe: true,
    defaultCommand: "codex",
    permissionModes: ["read-only", "auto", "full-access"],
    imPolicy: { forbiddenModes: ["full-access"], safeMode: "auto" },
    // codex 走 thread config model_reasoning_effort（0.180.0 协议枚举）
    efforts: ["minimal", "low", "medium", "high", "xhigh"],
  },
  workbuddy: {
    label: "WorkBuddy",
    protocol: "claude-stream",
    models: "static",
    attachments: true,
    versionProbe: false,
    defaultCommand: "node",
    permissionModes: ["default", "acceptEdits", "plan", "bypassPermissions"],
    imPolicy: { forbiddenModes: ["bypassPermissions"], safeMode: "default" },
    efforts: [],
    streamFlags: { permissionPromptTool: false, extraDirs: false },
  },
  acp: {
    label: "ACP",
    protocol: "acp",
    models: "none",
    attachments: true,
    versionProbe: false,
    permissionModes: [],
    imPolicy: { forbiddenModes: [] },
    efforts: [],
  },
};

export const AGENT_KINDS = Object.keys(AGENT_KIND_SPECS) as AgentKind[];

export function kindSpec(kind: AgentKind): AgentKindSpec {
  return AGENT_KIND_SPECS[kind];
}

// 由 kind 表派生的校验用常量（目录校验、客户端 DTO 镜像）
export const PERMISSION_MODES = Object.fromEntries(AGENT_KINDS.map((kind) => [kind, [...AGENT_KIND_SPECS[kind].permissionModes]])) as Record<AgentKind, string[]>;
export const EFFORT_LEVELS = Object.fromEntries(AGENT_KINDS.map((kind) => [kind, [...AGENT_KIND_SPECS[kind].efforts]])) as Record<AgentKind, string[]>;
