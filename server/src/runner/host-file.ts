import { mkdir, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import type { Server } from "node:http";
import { listen } from "../server.js";
import { PACKAGE_VERSION } from "../shared/version.js";

export function runnerStateDir(env: NodeJS.ProcessEnv = process.env): string {
  return join(env.HOME ?? homedir(), ".dsh-fleet", "runner");
}

export interface RunnerHostFile {
  version: string;
  port: number;
  pid: number;
  token: string;
  startedAt: string;
}

// runner 启动后回报实际地址与访问令牌：本机安装/连接流程只读这个文件（0600），端口与令牌不进任何配置
export async function writeRunnerHostFile(port: number, token: string, dir: string = runnerStateDir()): Promise<void> {
  await mkdir(dir, { recursive: true });
  const content: RunnerHostFile = { version: PACKAGE_VERSION, port, pid: process.pid, token, startedAt: new Date().toISOString() };
  await writeFile(join(dir, "host.json"), `${JSON.stringify(content)}\n`, { mode: 0o600 });
}

// 默认端口被占用自动顺延（升级时旧版仍持有默认端口，新版落到下一个）
export async function listenWithFallback(server: Server, startPort: number, maxTries = 20): Promise<URL> {
  let lastError: unknown;
  for (let attempt = 0; attempt < maxTries; attempt += 1) {
    try {
      return await listen(server, startPort + attempt);
    } catch (error) {
      lastError = error;
      if ((error as NodeJS.ErrnoException).code !== "EADDRINUSE") break;
    }
  }
  throw lastError;
}
