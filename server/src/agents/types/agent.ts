import type { Result } from "./result.js";

export type AgentKind = "claude-code" | "codex" | "workbuddy" | "acp";

export interface AgentEntry {
  id: string;
  kind: AgentKind;
  label: string;
  command: string;
  args: string[];
  preset: boolean;
  models?: string[];
  defaultModel?: string;
  defaultPermissionMode?: string;
  defaultEffort?: string;
}

export interface CatalogItem {
  id: string;
  kind: AgentKind;
  label: string;
  available: boolean;
  installable: boolean;
  // 镜像 kindSpec(kind).attachments：客户端据此开关附件入口，不再按 kind 名硬编码
  attachments?: boolean;
  permissionModes: string[];
  efforts: string[];
  models?: string[];
  defaultModel?: string;
  defaultPermissionMode?: string;
  defaultEffort?: string;
  // `<command> --version` 探测结果；只有可用的 claude-code / codex 条目才有
  version?: string;
  // PATH 上解析到的绝对路径（available 条目才有）+ 按路径推断的安装来源（Homebrew / npm；认不出不带）
  path?: string;
  source?: string;
}

export type AgentResult = Result<{ agent?: AgentEntry }>;

export interface AgentDirectoryListing {
  ok: true;
  agents: AgentEntry[];
  userIds: string[];
  builtinIds: string[];
}

export interface AgentModel {
  id: string;
  label?: string;
}

export interface ResolvedAgent {
  entry: AgentEntry;
  item: CatalogItem;
}
