import { PERMISSION_MODES, normalizeAgents } from "./config.js";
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

export function buildCatalog(configAgents: unknown, probe: Probe): CatalogItem[] {
  const items: CatalogItem[] = [];
  for (const entry of normalizeAgents(configAgents)) {
    const available = isAvailable(entry, probe);
    if (entry.preset && !available) continue;
    items.push({
      id: entry.id,
      kind: entry.kind,
      label: entry.label,
      available,
      permissionModes: [...PERMISSION_MODES[entry.kind]],
    });
  }
  return items;
}
