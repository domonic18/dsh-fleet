import { EFFORT_LEVELS, PERMISSION_MODES } from "./config.js";
import { isInstallable } from "./install.js";
import type { AgentEntry, CatalogItem } from "./types.js";

export interface Probe {
  fileExists(path: string): boolean;
  commandExists(command: string): boolean;
}

export function isAvailable(entry: AgentEntry, probe: Probe): boolean {
  if (entry.command.length === 0) return false;
  if (!entry.files.every((file) => probe.fileExists(file))) return false;
  return probe.commandExists(entry.command);
}

export function buildCatalog(entries: readonly AgentEntry[], probe: Probe): CatalogItem[] {
  const items: CatalogItem[] = [];
  for (const entry of entries) {
    const available = isAvailable(entry, probe);
    if (entry.preset && !available) continue;
    const item: CatalogItem = {
      id: entry.id,
      kind: entry.kind,
      label: entry.label,
      available,
      installable: isInstallable(entry.id),
      permissionModes: [...PERMISSION_MODES[entry.kind]],
      efforts: [...EFFORT_LEVELS[entry.kind]],
    };
    if (entry.models !== undefined) item.models = [...entry.models];
    if (entry.defaultModel !== undefined) item.defaultModel = entry.defaultModel;
    if (entry.defaultPermissionMode !== undefined) item.defaultPermissionMode = entry.defaultPermissionMode;
    if (entry.defaultEffort !== undefined) item.defaultEffort = entry.defaultEffort;
    items.push(item);
  }
  return items;
}
