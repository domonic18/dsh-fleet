export type AgentKind = "claude-code" | "codex" | "workbuddy" | "acp";

export interface AgentEntry {
  id: string;
  kind: AgentKind;
  label: string;
  command: string;
  args: string[];
  files: string[];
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

export interface AgentResult {
  ok: boolean;
  error?: string;
  notFound?: boolean;
  agent?: AgentEntry;
}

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
