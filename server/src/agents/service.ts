import { createAttachmentStore } from "./attachments.js";
import { buildCatalog } from "./catalog.js";
import { builtinAgentIds, normalizeAgents } from "./config.js";
import { createAgentDirectory, parseAgentSave } from "./directory.js";
import { startDriver } from "./driver.js";
import { createFsProbe } from "./fs-list.js";
import { createAgentsManager } from "./manager.js";
import type { AgentsManager, ManagerDeps } from "./manager.js";
import { createModelProbe } from "./model-probe.js";
import { createAgentsStoreFs, defaultAgentsDataDir } from "./store-fs.js";
import type { AttachmentStore } from "./attachments.js";
import type { AgentEntry, AgentModel, AgentResult, CatalogItem, ResolvedAgent } from "./types.js";

export interface AgentsServiceOptions {
  dataDir?: string;
  configAgents?: unknown;
  cancelGraceMs?: number;
  warn?(message: string): void;
}

export interface AgentsService {
  manager: AgentsManager;
  attachments: AttachmentStore;
  catalog(): CatalogItem[];
  entries(): AgentEntry[];
  userIds(): string[];
  builtinIds(): string[];
  models(agentId: string): Promise<AgentModel[] | undefined>;
  saveAgent(raw: unknown): Promise<AgentResult>;
  removeAgent(id: string): Promise<AgentResult>;
  dataDir: string;
}

export function createAgentsService(options: AgentsServiceOptions = {}): AgentsService {
  const dataDir = options.dataDir ?? defaultAgentsDataDir();
  const warn = options.warn;
  const fsOptions = warn === undefined ? { dataDir } : { dataDir, warn };
  const probe = createFsProbe();
  const modelProbe = createModelProbe();
  const configAgents = options.configAgents;
  const directory = createAgentDirectory(fsOptions);
  const entries = (): AgentEntry[] => normalizeAgents(configAgents, directory.list());
  const catalog = (): CatalogItem[] => buildCatalog(entries(), probe);
  const resolveAgent = (agentId: string): ResolvedAgent | undefined => {
    const list = entries();
    const entry = list.find((candidate) => candidate.id === agentId);
    const item = buildCatalog(list, probe).find((candidate) => candidate.id === agentId);
    return entry !== undefined && item !== undefined ? { entry, item } : undefined;
  };
  const store = createAgentsStoreFs(fsOptions);
  const attachments = createAttachmentStore(fsOptions);
  const managerDeps: ManagerDeps = { store, attachments, startDriver, resolveAgent };
  if (options.cancelGraceMs !== undefined) managerDeps.cancelGraceMs = options.cancelGraceMs;
  const manager = createAgentsManager(managerDeps);
  manager.repairStale().catch(() => undefined);

  // codex 动态探测，失败回退静态目录；ACP 驱动不消费 model，恒为空
  async function models(agentId: string): Promise<AgentModel[] | undefined> {
    const resolved = resolveAgent(agentId);
    if (resolved === undefined) return undefined;
    const fallback = (resolved.entry.models ?? []).map((id) => ({ id }));
    if (resolved.entry.kind === "acp") return [];
    if (resolved.entry.kind !== "codex") return fallback;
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

  return { manager, attachments, catalog, entries, userIds: directory.ids, builtinIds: builtinAgentIds, models, saveAgent, removeAgent, dataDir };
}
