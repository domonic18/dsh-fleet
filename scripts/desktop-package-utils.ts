// 桌面打包纯函数与钉版常量（供 package-macos 脚本与 vitest 单测共用，零副作用）

export const DESKTOP_NODE_VERSION = "v22.24.0";
export const DESKTOP_NODE_DIST_BASE = "https://nodejs.org/dist";

export type DesktopArch = "arm64" | "x64";

export const DESKTOP_ARCHES: readonly DesktopArch[] = ["arm64", "x64"];

// SHA-256 已与 nodejs.org 官方 SHASUMS256.txt 逐项核对（两个 tarball 均实测 shasum 复核）
export const NODE_TARBALL_SHA256: Record<DesktopArch, string> = {
  arm64: "3c50870c74752340f1413be9b5005f1b1d71dbbe8e1a890a9425568614a75b5b",
  x64: "c31d8e8e0312aa534472f9bbc08745cc00df11ec32038a29a52c34a486478741",
};

const NODE_TAR_ARCH: Record<DesktopArch, string> = { arm64: "arm64", x64: "x64" };

export function nodeArchiveName(arch: DesktopArch): string {
  return `node-${DESKTOP_NODE_VERSION}-darwin-${NODE_TAR_ARCH[arch]}.tar.gz`;
}

export function nodeTarPrefix(arch: DesktopArch): string {
  return `node-${DESKTOP_NODE_VERSION}-darwin-${NODE_TAR_ARCH[arch]}`;
}

// 精简 Node：只留运行时本体 + npm（供桌面端一键安装 Agent）+ LICENSE，不装 include/share/文档
export function nodeMinimalMembers(arch: DesktopArch): string[] {
  const prefix = nodeTarPrefix(arch);
  return [`${prefix}/bin/node`, `${prefix}/bin/npm`, `${prefix}/lib/node_modules/npm`, `${prefix}/LICENSE`];
}

// ditto --arch 用的是 CPU 架构名；Mach-O lipo -archs 也用同一套名字
export function machCpuArch(arch: DesktopArch): string {
  return arch === "arm64" ? "arm64" : "x86_64";
}

export function parseLipoArchs(output: string): string[] {
  return output
    .split(/[\s\n]+/)
    .map((part) => part.trim())
    .filter((part) => part === "arm64" || part === "x86_64");
}

// 内置 node 跑在 hardened runtime 下需要允许 JIT / 未签名可执行内存 / 加载外部插件；外层 App 不带这三项
export function nodeEntitlementsPlist(): string {
  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
    '<plist version="1.0">',
    "<dict>",
    "  <key>com.apple.security.cs.allow-jit</key>",
    "  <true/>",
    "  <key>com.apple.security.cs.allow-unsigned-executable-memory</key>",
    "  <true/>",
    "  <key>com.apple.security.cs.disable-library-validation</key>",
    "  <true/>",
    "</dict>",
    "</plist>",
    "",
  ].join("\n");
}

export function desktopDmgFileName(version: string, arch: DesktopArch): string {
  return `dsh-fleet-${version}-macos-${arch}.dmg`;
}

export function sha256SumsContent(entries: readonly { fileName: string; sha256: string }[]): string {
  const sorted = [...entries].sort((a, b) => a.fileName.localeCompare(b.fileName));
  return sorted.map((entry) => `${entry.sha256}  ${entry.fileName}`).join("\n") + "\n";
}
