import type { Probe } from "./fs-list.js";
import { isInstallable } from "./install.js";
import { kindSpec } from "./kinds.js";
import type { AgentEntry, CatalogItem } from "./types.js";

// 安装来源只按路径前缀推断（Intel Homebrew 的符号链接在 /usr/local 下，同样归 Homebrew）；认不出不带，UI 不显示
export function installSource(path: string, dataDir: string): string | undefined {
  if (path.startsWith(`${dataDir}/install/`)) return "npm";
  if (path.startsWith("/opt/homebrew/") || path.startsWith("/usr/local/")) return "Homebrew";
  if (/\/(\.nvm|\.volta|\.npm-global|node_modules)\//.test(path)) return "npm";
  return undefined;
}

export function isAvailable(entry: AgentEntry, probe: Probe): boolean {
  if (entry.command.length === 0) return false;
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
      installable: isInstallable(entry.kind),
      attachments: kindSpec(entry.kind).attachments,
      permissionModes: [...kindSpec(entry.kind).permissionModes],
      efforts: [...kindSpec(entry.kind).efforts],
    };
    if (entry.models !== undefined) item.models = [...entry.models];
    if (entry.defaultModel !== undefined) item.defaultModel = entry.defaultModel;
    if (entry.defaultPermissionMode !== undefined) item.defaultPermissionMode = entry.defaultPermissionMode;
    if (entry.defaultEffort !== undefined) item.defaultEffort = entry.defaultEffort;
    items.push(item);
  }
  return items;
}
