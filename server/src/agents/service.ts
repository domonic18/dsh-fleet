import { buildCatalog } from "./catalog.js";
import { findAgent } from "./config.js";
import { startDriver } from "./driver.js";
import { createFsProbe } from "./fs-list.js";
import { createAgentsManager } from "./manager.js";
import type { AgentsManager, ManagerDeps } from "./manager.js";
import { createAgentsStoreFs, defaultAgentsDataDir } from "./store-fs.js";
import type { CatalogItem, ResolvedAgent } from "./types.js";

export interface AgentsServiceOptions {
  dataDir?: string;
  configAgents?: unknown;
  cancelGraceMs?: number;
  warn?(message: string): void;
}

export interface AgentsService {
  manager: AgentsManager;
  catalog(): CatalogItem[];
  dataDir: string;
}

export function createAgentsService(options: AgentsServiceOptions = {}): AgentsService {
  const dataDir = options.dataDir ?? defaultAgentsDataDir();
  const probe = createFsProbe();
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
  return { manager, catalog, dataDir };
}
