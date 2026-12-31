import { readFileSync } from "node:fs";

// 单文件 runner 包没有仓库根 package.json 可读：构建时经 esbuild define 注入版本
declare const __FLEET_BUNDLED_VERSION__: string | undefined;
const bundledVersion = typeof __FLEET_BUNDLED_VERSION__ === "string" ? __FLEET_BUNDLED_VERSION__ : undefined;

// 版本唯一出处：仓库根 package.json（/api/healthz、协议握手 clientInfo 共用；打包产物用构建注入值）
export const PACKAGE_VERSION: string = bundledVersion ?? (JSON.parse(readFileSync(new URL("../../../package.json", import.meta.url), "utf8")) as { version: string }).version;

const COMMIT_PATTERN = /^[0-9a-f]{7,40}$/i;

// 提交号：FLEET_COMMIT（make start 注入）优先，其次部署脚本写在仓库根的 .deploy-commit；认不出就不带
export function readAppCommit(
  env: { FLEET_COMMIT?: string } = process.env,
  file: URL = new URL("../../../.deploy-commit", import.meta.url),
): string | undefined {
  const fromEnv = env.FLEET_COMMIT?.trim();
  if (fromEnv !== undefined && COMMIT_PATTERN.test(fromEnv)) return fromEnv.toLowerCase();
  try {
    const first = readFileSync(file, "utf8").split(/\s+/)[0] ?? "";
    return COMMIT_PATTERN.test(first) ? first.toLowerCase() : undefined;
  } catch {
    return undefined;
  }
}

// 进程内只解析一次（部署脚本先写 .deploy-commit 再重启服务）
export const APP_COMMIT: string | undefined = readAppCommit();
