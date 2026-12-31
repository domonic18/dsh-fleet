import { existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";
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
  mkdirSync(dirname(file), { recursive: true, mode: 0o700 });
  const payload: DesktopHostFile = { version: PACKAGE_VERSION, port, pid, token, startedAt: new Date().toISOString() };
  const tmp = `${file}.${String(pid)}.tmp`;
  writeFileSync(tmp, `${JSON.stringify(payload)}\n`, { mode: 0o600 });
  renameSync(tmp, file);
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
