import { buildCatalog } from "./catalog.js";
import { findAgent } from "./config.js";
import { startDriver } from "./driver.js";
import { createFsProbe } from "./fs-list.js";
import { createAgentsManager } from "./manager.js";
import type { AgentsManager, ManagerDeps } from "./manager.js";
import { createModelProbe } from "./model-probe.js";
import { createAgentsStoreFs, defaultAgentsDataDir } from "./store-fs.js";
import type { AgentModel, CatalogItem, ResolvedAgent } from "./types.js";

export interface AgentsServiceOptions {
  dataDir?: string;
  configAgents?: unknown;
  cancelGraceMs?: number;
  warn?(message: string): void;
}

export interface AgentsService {
  manager: AgentsManager;
  catalog(): CatalogItem[];
  models(agentId: string): Promise<AgentModel[] | undefined>;
  dataDir: string;
}

export function createAgentsService(options: AgentsServiceOptions = {}): AgentsService {
  const dataDir = options.dataDir ?? defaultAgentsDataDir();
  const probe = createFsProbe();
  const modelProbe = createModelProbe();
  const configAgents = options.configAgents;
  const catalog = (): CatalogItem[] => buildCatalog(configAgents, probe);
  const resolveAgent = (agentId: string): ResolvedAgent | undefined => {
    const item = catalog().find((candidate) => candidate.id === agentId);
    const entry = findAgent(configAgents, agentId);
    return item !== undefined && entry !== undefined ? { entry, item } : undefined;
  };
  const store = createAgentsStoreFs(options.warn === undefined ? { dataDir } : { dataDir, warn: options.warn });
  const managerDeps: ManagerDeps = { store, startDriver, resolveAgent };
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

  return { manager, catalog, models, dataDir };
}
