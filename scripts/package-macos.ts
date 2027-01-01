// 桌面 macOS 打包主脚本：构建 Flutter Release(universal) → 按架构切薄 → 注入精简 Node / 服务端 bundle / Web
// → 由内向外签名 → 可选公证 staple → 打 DMG 与 SHA256SUMS。
// 默认 ad-hoc 签名（identity = "-"）；正式发版在维护者本机传 FLEET_MAC_IDENTITY 与 FLEET_MAC_NOTARY_PROFILE。
import { execFileSync } from "node:child_process";
import { cpSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  DESKTOP_ARCHES,
  desktopDmgFileName,
  machCpuArch,
  nodeEntitlementsPlist,
  parseLipoArchs,
  sha256SumsContent,
  type DesktopArch,
} from "./desktop-package-utils.js";
import { ensureNodeArchive, installMinimalNode, sha256File } from "./desktop-runtime.js";
import { buildServerBundle } from "./build-server.js";

const rootDir = fileURLToPath(new URL("..", import.meta.url));
const appDir = join(rootDir, "app");
const appProductName = "dsh-fleet";

function run(command: string, args: string[], cwd = rootDir): void {
  execFileSync(command, args, { cwd, stdio: "inherit", env: process.env });
}

function runOut(command: string, args: string[]): string {
  return execFileSync(command, args, { encoding: "utf8" }).trim();
}

function collectInnerSigningTargets(dir: string): string[] {
  if (!existsSync(dir)) return [];
  const found: string[] = [];
  const visit = (current: string): void => {
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const full = join(current, entry.name);
      if (entry.isDirectory() && entry.name.endsWith(".framework")) found.push(full);
      else if (entry.isDirectory()) visit(full);
      else if (entry.name.endsWith(".dylib")) found.push(full);
    }
  };
  visit(dir);
  return found.sort((a, b) => b.length - a.length);
}

function signBundle(appPath: string, identity: string): void {
  const isAdhoc = identity === "-";
  const baseArgs = isAdhoc
    ? ["--force", "--sign", identity]
    : ["--force", "--sign", identity, "--options", "runtime", "--timestamp"];
  const sign = (target: string, entitlements?: string): void => {
    run("codesign", [...baseArgs, ...(entitlements ? ["--entitlements", entitlements] : []), target]);
  };

  for (const target of collectInnerSigningTargets(join(appPath, "Contents", "Frameworks"))) sign(target);

  const entDir = mkdtempSync(join(tmpdir(), "fleet-node-ent-"));
  try {
    const nodeEntPath = join(entDir, "node.entitlements.plist");
    writeFileSync(nodeEntPath, nodeEntitlementsPlist(), { mode: 0o644 });
    sign(join(appPath, "Contents", "Resources", "node", "bin", "node"), nodeEntPath);
    sign(appPath, join(appDir, "macos", "Runner", "Release.entitlements"));
  } finally {
    rmSync(entDir, { recursive: true, force: true });
  }
  run("codesign", ["--verify", "--deep", "--strict", "--verbose=2", appPath]);
}

function notarizeIfNeeded(appPath: string, identity: string, notaryProfile: string): void {
  if (identity === "-" || !notaryProfile) return;
  const zipPath = join(tmpdir(), `fleet-notary-${process.pid}-${basename(appPath)}.zip`);
  try {
    run("ditto", ["-c", "-k", "--keepParent", appPath, zipPath], dirname(appPath));
    run("xcrun", ["notarytool", "submit", zipPath, "--keychain-profile", notaryProfile, "--wait"]);
    run("xcrun", ["stapler", "staple", appPath]);
    run("xcrun", ["stapler", "validate", appPath]);
  } finally {
    rmSync(zipPath, { force: true });
  }
}

function makeDmg(appPath: string, version: string, arch: DesktopArch, outDir: string, identity: string): string {
  const stageRoot = mkdtempSync(join(tmpdir(), `fleet-dmg-root-${arch}-`));
  try {
    const stagedApp = join(stageRoot, `${appProductName}.app`);
    run("ditto", [appPath, stagedApp]);
    symlinkSync("/Applications", join(stageRoot, "Applications"));
    const dmgPath = join(outDir, desktopDmgFileName(version, arch));
    run("hdiutil", ["create", "-volname", appProductName, "-srcfolder", stageRoot, "-ov", "-format", "UDZO", dmgPath]);
    if (identity !== "-") run("codesign", ["--force", "--sign", identity, "--timestamp", dmgPath]);
    run("hdiutil", ["verify", dmgPath]);
    return dmgPath;
  } finally {
    rmSync(stageRoot, { recursive: true, force: true });
  }
}

async function assembleArch(
  universalApp: string,
  arch: DesktopArch,
  version: string,
  outDir: string,
  identity: string,
  notaryProfile: string,
): Promise<string> {
  const workDir = mkdtempSync(join(tmpdir(), `fleet-pkg-${arch}-`));
  try {
    const appPath = join(workDir, `${appProductName}.app`);
    run("ditto", ["--arch", machCpuArch(arch), universalApp, appPath]);
    const exePath = join(appPath, "Contents", "MacOS", appProductName);
    const thinArchs = parseLipoArchs(runOut("lipo", ["-archs", exePath]));
    if (thinArchs.length !== 1 || thinArchs[0] !== machCpuArch(arch)) {
      throw new Error(`${arch} 切薄后架构异常：${thinArchs.join(",")}`);
    }

    const resources = join(appPath, "Contents", "Resources");
    mkdirSync(join(resources, "server"), { recursive: true });
    cpSync(join(rootDir, "dist", "server", "fleet-server.mjs"), join(resources, "server", "fleet-server.mjs"));
    cpSync(join(appDir, "build", "web"), join(resources, "web"), { recursive: true, verbatimSymlinks: true });

    const cacheDir = process.env.FLEET_NODE_CACHE_DIR ?? join(rootDir, "node_modules", ".cache", "dsh-fleet-node");
    const archive = await ensureNodeArchive(arch, cacheDir);
    installMinimalNode(archive, join(resources, "node"), arch);

    signBundle(appPath, identity);
    notarizeIfNeeded(appPath, identity, notaryProfile);
    return makeDmg(appPath, version, arch, outDir, identity);
  } finally {
    rmSync(workDir, { recursive: true, force: true });
  }
}

async function main(): Promise<void> {
  if (process.platform !== "darwin") throw new Error("桌面 macOS 打包只能在 macOS 上执行");

  const pkg = JSON.parse(readFileSync(join(rootDir, "package.json"), "utf8")) as { version: string };
  const version = process.env.FLEET_DESKTOP_VERSION?.trim() || pkg.version;
  const buildNumber = process.env.FLEET_DESKTOP_BUILD_NUMBER?.trim() || "1";
  const identity = process.env.FLEET_MAC_IDENTITY?.trim() || "-";
  const notaryProfile = process.env.FLEET_MAC_NOTARY_PROFILE?.trim() ?? "";

  if (identity !== "-" && !notaryProfile && process.env.FLEET_ALLOW_UNNOTARIZED !== "1") {
    throw new Error("使用非 ad-hoc 签名时必须设置 FLEET_MAC_NOTARY_PROFILE（临时跳过需显式 FLEET_ALLOW_UNNOTARIZED=1）");
  }

  await buildServerBundle(join(rootDir, "dist", "server", "fleet-server.mjs"));
  run("flutter", ["pub", "get"], appDir);
  run("flutter", ["build", "web"], appDir);
  // 桌面原生入口是 main_desktop.dart（默认 lib/main.dart 是 Web/通用入口，桌面壳跑它会抛 UnsupportedError）
  run("flutter", ["build", "macos", "--release", "-t", "lib/main_desktop.dart", "--build-name", version, "--build-number", buildNumber], appDir);

  const universalApp = join(appDir, "build", "macos", "Build", "Products", "Release", `${appProductName}.app`);
  if (!existsSync(universalApp) || lstatSync(universalApp).isSymbolicLink()) {
    throw new Error(`未找到 macOS Release 产物：${universalApp}`);
  }
  const universalArchs = parseLipoArchs(runOut("lipo", ["-archs", join(universalApp, "Contents", "MacOS", appProductName)]));
  if (!universalArchs.includes("arm64") || !universalArchs.includes("x86_64")) {
    throw new Error(`期望 universal 构建（含 arm64 与 x86_64），实际：${universalArchs.join(",")}`);
  }

  const outDir = join(rootDir, "dist", "desktop");
  rmSync(outDir, { recursive: true, force: true });
  mkdirSync(outDir, { recursive: true });

  const dmgs: string[] = [];
  for (const arch of DESKTOP_ARCHES) {
    console.log(`\n=== 组装 ${arch} 桌面包（签名 identity=${identity}）===`);
    dmgs.push(await assembleArch(universalApp, arch, version, outDir, identity, notaryProfile));
  }

  const sums = sha256SumsContent(dmgs.map((p) => ({ fileName: basename(p), sha256: sha256File(p) })));
  writeFileSync(join(outDir, "SHA256SUMS.txt"), sums);
  console.log(`\n桌面 DMG 已生成：\n${sums}`);
}

if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  await main();
}
