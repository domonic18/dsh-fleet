import { readFile } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";

// ~/.ssh/config 只读导入（对齐 orca「同步 ~/.ssh/config」）：只解析 Host / HostName / User / Port / IdentityFile，
// 不改写原文件；含通配符（* ? !）的 Host 块跳过（不是具体主机）
export interface SshConfigEntry {
  alias: string;
  host: string;
  username?: string;
  port?: number;
  identityFile?: string;
}

export function parseSshConfig(text: string): SshConfigEntry[] {
  const entries: SshConfigEntry[] = [];
  let current: SshConfigEntry | undefined;
  const seen = new Set<string>();
  for (const rawLine of text.split("\n")) {
    const line = rawLine.trim();
    if (line.length === 0 || line.startsWith("#") || line.includes("\0")) continue;
    const match = /^([A-Za-z]+)\s*=?\s*(.*)$/.exec(line);
    if (match === null) continue;
    const key = match[1]!.toLowerCase();
    const value = (match[2] ?? "").trim().replace(/^"(.*)"$/, "$1");
    if (key === "host") {
      const alias = value.split(/\s+/)[0] ?? "";
      current = alias.length === 0 || /[*?!]/.test(alias) || seen.has(alias) ? undefined : { alias, host: alias };
      if (current !== undefined) {
        seen.add(alias);
        entries.push(current);
      }
      continue;
    }
    // Match 块有条件语义：其后的键不能算进上一个 Host
    if (key === "match") current = undefined;
    if (current === undefined) continue;
    // 与 ssh 一致：同一块里首次出现的值生效
    if (key === "hostname" && current.host === current.alias && value.length > 0) current.host = value;
    if (key === "user" && current.username === undefined && value.length > 0) current.username = value;
    if (key === "port" && current.port === undefined) {
      const port = Number(value);
      if (Number.isInteger(port) && port >= 1 && port <= 65535) current.port = port;
    }
    if (key === "identityfile" && current.identityFile === undefined && value.length > 0) current.identityFile = value;
  }
  return entries;
}

export async function readSshConfig(path = join(homedir(), ".ssh", "config")): Promise<SshConfigEntry[]> {
  try {
    return parseSshConfig(await readFile(path, "utf8"));
  } catch {
    // 没有 ~/.ssh/config 或不可读：按空目录处理
    return [];
  }
}
