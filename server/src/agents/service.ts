import { createAttachmentStore } from "./attachments.js";
import { buildCatalog, installSource } from "./catalog.js";
import { builtinAgentIds, normalizeAgents } from "./config.js";
import { kindSpec } from "./kinds.js";
import { createAgentDirectory, parseAgentSave } from "./directory.js";
import { startDriver } from "./driver.js";
import { createFsProbe, listDirectories, withRealPaths } from "./fs-list.js";
import type { DirectoryListing, WorkspaceView } from "./fs-list.js";
import { homeDirectory } from "./paths.js";
import type { FileFindListing, FileTreeListing } from "./fs-tree.js";
import { findEntries, listEntries } from "./fs-tree.js";
import { createGitStatus } from "./git-status.js";
import type { GitStatusResult } from "./git-status.js";
import { createInstaller, isInstallable } from "./install.js";
import type { InstallStatus } from "./install.js";
import { createAgentsManager } from "./manager.js";
import type { AgentsManager, ManagerDeps } from "./manager.js";
import { createModelProbe } from "./model-probe.js";
import { createAgentsStoreFs, defaultAgentsDataDir } from "./store-fs.js";
import { createVersionProbe } from "./version-probe.js";
import type { AttachmentStore } from "./attachments.js";
import type { AgentEntry, AgentModel, AgentResult, CatalogItem, ConversationRecord, ResolvedAgent } from "./types.js";
import { createWorkspaceFiles } from "./workspace-files.js";
import type { WorkspaceFiles } from "./workspace-files.js";

const PURGE_INTERVAL_MS = 24 * 60 * 60 * 1000;

export interface AgentsServiceOptions {
  dataDir?: string;
  configAgents?: unknown;
  env?: NodeJS.ProcessEnv;
  cancelGraceMs?: number;
  warn?(message: string): void;
}

export interface AgentsStateView {
  workspaces: WorkspaceView[];
  conversations: ConversationRecord[];
  pendingRequests: Record<string, number>;
  catalog: CatalogItem[];
  home: string;
  dataDir: string;
}

// 目录快照的聚合（GET /api/agents/state）：路由只发这个结果；工作区带 realPath 供 DSH 会话归属判定
export async function createAgentsState(source: {
  manager: Pick<AgentsManager, "listWorkspaces" | "listConversations" | "pendingRequests">;
  catalog(): Promise<CatalogItem[]>;
  dataDir: string;
}): Promise<AgentsStateView> {
  const catalog = await source.catalog();
  return {
    workspaces: withRealPaths(source.manager.listWorkspaces()),
    conversations: source.manager.listConversations(),
    pendingRequests: source.manager.pendingRequests(),
    catalog,
    home: homeDirectory(),
    dataDir: source.dataDir,
  };
}

export interface AgentsService {
  manager: AgentsManager;
  // 启动修复（中断残留回合收尾）与首轮清理完成 Promise：对外监听与 IM 启动前须 await
  ready: Promise<void>;
  attachments: AttachmentStore;
  state(): Promise<AgentsStateView>;
  catalog(): Promise<CatalogItem[]>;
  entries(): AgentEntry[];
  userIds(): string[];
  builtinIds(): string[];
  models(agentId: string): Promise<AgentModel[] | undefined>;
  saveAgent(raw: unknown): Promise<AgentResult>;
  removeAgent(id: string): Promise<AgentResult>;
  startInstall(agentId: string): AgentResult;
  installStatus(agentId: string): InstallStatus;
  fileTree(path: string): FileTreeListing;
  findFiles(path: string, query: string): Promise<FileFindListing>;
  listDirectories(path: string): DirectoryListing;
  gitStatus(path: string): Promise<GitStatusResult>;
  // 机器人目录内的文件读取与增删改（路径限定在已登记机器人目录内）
  files: WorkspaceFiles;
  dispose(): void;
  dataDir: string;
}

export function createAgentsService(options: AgentsServiceOptions = {}): AgentsService {
  const dataDir = options.dataDir ?? defaultAgentsDataDir();
  const warn = options.warn;
  const fsOptions = warn === undefined ? { dataDir } : { dataDir, warn };
  const probe = createFsProbe(options.env);
  const modelProbe = createModelProbe();
  const versionProbe = createVersionProbe();
  const gitStatus = createGitStatus({ commandPath: probe.commandPath });
  const configAgents = options.configAgents;
  const directory = createAgentDirectory(fsOptions);
  const entries = (): AgentEntry[] => normalizeAgents(configAgents, directory.list());
  // 版本探测只给可用的 claude / codex 条目（version-probe 内部按 kind 过滤）；失败不显示不阻塞目录
  const catalog = async (): Promise<CatalogItem[]> => {
    const list = entries();
    const items = buildCatalog(list, probe);
    const entryById = new Map(list.map((entry) => [entry.id, entry]));
    for (const item of items) {
      const entry = entryById.get(item.id);
      if (entry === undefined || !item.available) continue;
      const path = probe.commandPath(entry.command);
      if (path === undefined) continue;
      item.path = path;
      const source = installSource(path, dataDir);
      if (source !== undefined) item.source = source;
    }
    await Promise.all(
      items.map(async (item) => {
        const entry = entryById.get(item.id);
        if (entry === undefined || !item.available) return;
        try {
          item.version = await versionProbe.version(entry);
        } catch {
          /* 探测失败不显示版本 */
        }
      }),
    );
    return items;
  };
  // 发消息、建对话都要用：只给这一条建目录项，不为整个目录做 PATH 扫描
  const resolveAgent = (agentId: string): ResolvedAgent | undefined => {
    const entry = entries().find((candidate) => candidate.id === agentId);
    if (entry === undefined) return undefined;
    const item = buildCatalog([entry], probe)[0];
    return item === undefined ? undefined : { entry, item };
  };
  const store = createAgentsStoreFs(fsOptions);
  const files = createWorkspaceFiles({ dataDir, roots: () => store.listWorkspaces().map((record) => record.path) });
  const attachments = createAttachmentStore(fsOptions);
  const managerDeps: ManagerDeps = { store, attachments, startDriver, resolveAgent };
  if (options.cancelGraceMs !== undefined) managerDeps.cancelGraceMs = options.cancelGraceMs;
  const manager = createAgentsManager(managerDeps);
  const purge = (): void => {
    files.purgeTrash();
    manager.purgeExpired().catch(() => undefined);
  };
  const ready = manager.repairStale().catch(() => undefined).then(purge);
  // 常驻服务可能几周不重启，软删到期清理不能只靠启动时跑一次
  const purgeTimer = setInterval(purge, PURGE_INTERVAL_MS);
  purgeTimer.unref();

  // 安装成功的唯一落点：以当前生效条目为底只改 command，直指自有目录里的平台二进制（绝对路径，不再依赖 PATH）
  const installer = createInstaller({
    dataDir,
    ...(options.env === undefined ? {} : { env: options.env }),
    onInstalled: async (agentId, binaryPath) => {
      const current = entries().find((entry) => entry.id === agentId);
      if (current === undefined) throw new Error("Agent 不存在");
      await directory.save({ ...current, command: binaryPath });
    },
  });

  function startInstall(agentId: string): AgentResult {
    const entry = entries().find((candidate) => candidate.id === agentId);
    if (entry === undefined) return { ok: false, error: "Agent 不存在", notFound: true };
    if (!isInstallable(entry.kind)) return { ok: false, error: "该 Agent 不支持在此主机一键安装" };
    return installer.start(agentId, entry.kind);
  }

  // 模型来源按 kind 表：none 恒为空（ACP 驱动不消费 model）、static 用条目自带目录、probe 动态探测失败回退静态目录
  async function models(agentId: string): Promise<AgentModel[] | undefined> {
    const resolved = resolveAgent(agentId);
    if (resolved === undefined) return undefined;
    const source = kindSpec(resolved.entry.kind).models;
    if (source === "none") return [];
    const fallback = (resolved.entry.models ?? []).map((id) => ({ id }));
    if (source !== "probe") return fallback;
    try {
      return await modelProbe.listModels(resolved.entry);
    } catch {
      return fallback;
    }
  }

  // 写入后只回收该 Agent 空闲对话的进程；运行中的回合不打断，下次发消息按 entryKey 重建。
  // 覆盖内置条目时 kind 可省略（沿用内置类型），但不能改成别的类型
  async function saveAgent(raw: unknown): Promise<AgentResult> {
    const id = typeof raw === "object" && raw !== null ? (raw as Record<string, unknown>).id : undefined;
    const existing = typeof id === "string" ? (directory.get(id) ?? entries().find((entry) => entry.id === id)) : undefined;
    const parsed = parseAgentSave(raw, existing);
    if ("problems" in parsed) return { ok: false, error: parsed.problems.join("；") };
    try {
      await directory.save(parsed.entry);
    } catch {
      return { ok: false, error: "Agent 写入失败" };
    }
    manager.killAgentRuntimes(parsed.entry.id);
    return { ok: true, agent: parsed.entry };
  }

  // 删除自定义条目 = 内置条目恢复默认；纯自定义条目直接消失
  async function removeAgent(id: string): Promise<AgentResult> {
    let removed: boolean;
    try {
      removed = await directory.remove(id);
    } catch {
      return { ok: false, error: "Agent 删除失败" };
    }
    if (!removed) return { ok: false, error: "没有可删除的自定义 Agent", notFound: true };
    manager.killAgentRuntimes(id);
    return { ok: true };
  }

  function dispose(): void {
    clearInterval(purgeTimer);
    manager.dispose();
    installer.dispose();
  }

  return {
    manager,
    ready,
    attachments,
    state: () => createAgentsState({ manager, catalog, dataDir }),
    catalog,
    entries,
    userIds: directory.ids,
    builtinIds: builtinAgentIds,
    models,
    saveAgent,
    removeAgent,
    startInstall,
    installStatus: installer.status,
    fileTree: listEntries,
    findFiles: findEntries,
    listDirectories,
    gitStatus,
    files,
    dispose,
    dataDir,
  };
}
