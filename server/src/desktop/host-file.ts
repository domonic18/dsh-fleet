import { existsSync, readFileSync, rmSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { writeJsonFileAtomicSync } from "../shared/json-file.js";
import { PACKAGE_VERSION } from "../shared/version.js";

export interface DesktopHostFile {
  version: string;
  port: number;
  pid: number;
  token: string;
  startedAt: string;
}

// 桌面壳默认状态文件落在独立 desktop/ 子目录，避开 agents store-fs 的记录目录扫描
export function desktopHostFilePath(env: NodeJS.ProcessEnv = process.env): string {
  const explicit = env.FLEET_HOST_FILE?.trim();
  if (explicit !== undefined && explicit.length > 0) return resolve(explicit);
  const home = env.HOME ?? homedir();
  return join(home, ".dsh-fleet", "desktop", "host.json");
}

export function writeDesktopHostFile(file: string, port: number, token: string, pid = process.pid): void {
  const payload: DesktopHostFile = { version: PACKAGE_VERSION, port, pid, token, startedAt: new Date().toISOString() };
  writeJsonFileAtomicSync(file, payload, { mode: 0o600 });
}

// 只删自己写的那份（pid 对得上才删），防止旧进程退出时误删新实例已覆盖的 host.json
export function removeDesktopHostFileIfOwned(file: string, pid = process.pid): void {
  try {
    if (!existsSync(file)) return;
    const record: unknown = JSON.parse(readFileSync(file, "utf8"));
    if ((record as { pid?: unknown }).pid !== pid) return;
    rmSync(file, { force: true });
  } catch {
    rmSync(file, { force: true });
  }
}
