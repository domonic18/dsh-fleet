// 下载并 SHA-256 校验钉版 Node，精简解包进 App 的 Resources/node（仅 macOS 打包流程调用）
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import {
  DESKTOP_NODE_DIST_BASE,
  DESKTOP_NODE_VERSION,
  NODE_TARBALL_SHA256,
  machCpuArch,
  nodeArchiveName,
  nodeMinimalMembers,
  parseLipoArchs,
  type DesktopArch,
} from "./desktop-package-utils.js";

export function sha256File(filePath: string): string {
  return createHash("sha256").update(readFileSync(filePath)).digest("hex");
}

export async function ensureNodeArchive(arch: DesktopArch, cacheDir: string): Promise<string> {
  mkdirSync(cacheDir, { recursive: true });
  const target = join(cacheDir, nodeArchiveName(arch));
  const expected = NODE_TARBALL_SHA256[arch];

  if (existsSync(target)) {
    if (sha256File(target) === expected) return target;
    rmSync(target, { force: true });
  }

  const url = `${DESKTOP_NODE_DIST_BASE}/${DESKTOP_NODE_VERSION}/${nodeArchiveName(arch)}`;
  const response = await fetch(url);
  if (!response.ok) throw new Error(`下载 Node 失败 HTTP ${response.status}：${url}`);
  const bytes = Buffer.from(await response.arrayBuffer());
  const actual = createHash("sha256").update(bytes).digest("hex");
  if (actual !== expected) {
    throw new Error(`Node 包 SHA-256 校验失败（${arch}）：期望 ${expected}，实际 ${actual}`);
  }

  const tmp = `${target}.${process.pid}.tmp`;
  writeFileSync(tmp, bytes, { mode: 0o644 });
  renameSync(tmp, target);
  return target;
}

export function installMinimalNode(archivePath: string, destDir: string, arch: DesktopArch): void {
  rmSync(destDir, { recursive: true, force: true });
  mkdirSync(destDir, { recursive: true });
  execFileSync("tar", ["-xzf", archivePath, "-C", destDir, "--strip-components=1", ...nodeMinimalMembers(arch)], {
    stdio: "inherit",
  });

  const nodeBin = join(destDir, "bin", "node");
  const npmCli = join(destDir, "lib", "node_modules", "npm", "bin", "npm-cli.js");
  if (!existsSync(npmCli) || !existsSync(join(destDir, "bin", "npm"))) {
    throw new Error(`精简 Node 解包缺少 npm 文件：${destDir}`);
  }
  chmodSync(nodeBin, 0o755);

  const archs = parseLipoArchs(execFileSync("lipo", ["-archs", nodeBin], { encoding: "utf8" }));
  if (!archs.includes(machCpuArch(arch))) {
    throw new Error(`内置 node 架构不符：期望 ${machCpuArch(arch)}，实际 ${archs.join(",")}`);
  }
  if (statSync(nodeBin).size === 0) throw new Error(`内置 node 为空文件：${nodeBin}`);
}
