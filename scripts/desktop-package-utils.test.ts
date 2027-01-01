import { describe, expect, it } from "vitest";
import {
  desktopDmgFileName,
  machCpuArch,
  nodeArchiveName,
  nodeEntitlementsPlist,
  nodeMinimalMembers,
  nodeTarPrefix,
  parseLipoArchs,
  sha256SumsContent,
} from "./desktop-package-utils.js";

describe("桌面打包纯函数", () => {
  it("Node tarball 名称、顶层前缀与精简成员路径一致", () => {
    expect(nodeArchiveName("arm64")).toBe("node-v22.24.0-darwin-arm64.tar.gz");
    expect(nodeArchiveName("x64")).toBe("node-v22.24.0-darwin-x64.tar.gz");
    expect(nodeTarPrefix("x64")).toBe("node-v22.24.0-darwin-x64");
    const members = nodeMinimalMembers("arm64");
    expect(members).toEqual([
      "node-v22.24.0-darwin-arm64/bin/node",
      "node-v22.24.0-darwin-arm64/bin/npm",
      "node-v22.24.0-darwin-arm64/lib/node_modules/npm",
      "node-v22.24.0-darwin-arm64/LICENSE",
    ]);
    expect(members.some((m) => m.includes("include"))).toBe(false);
  });

  it("lipo 架构解析与 ditto 架构映射", () => {
    expect(parseLipoArchs("x86_64 arm64\n")).toEqual(["x86_64", "arm64"]);
    expect(parseLipoArchs("arm64\n")).toEqual(["arm64"]);
    expect(parseLipoArchs("Non-fat file: foo is architecture: arm64")).toEqual(["arm64"]);
    expect(machCpuArch("arm64")).toBe("arm64");
    expect(machCpuArch("x64")).toBe("x86_64");
  });

  it("内置 node entitlements 只含三项 JIT 权限且外层不需要", () => {
    const plist = nodeEntitlementsPlist();
    expect(plist).toContain("com.apple.security.cs.allow-jit");
    expect(plist).toContain("com.apple.security.cs.allow-unsigned-executable-memory");
    expect(plist).toContain("com.apple.security.cs.disable-library-validation");
    expect(plist).not.toContain("app-sandbox");
  });

  it("DMG 命名与 SHA256SUMS 内容稳定排序、格式兼容 shasum -c", () => {
    expect(desktopDmgFileName("0.1.0", "x64")).toBe("dsh-fleet-0.1.0-macos-x64.dmg");
    const content = sha256SumsContent([
      { fileName: "dsh-fleet-0.1.0-macos-x64.dmg", sha256: "b".repeat(64) },
      { fileName: "dsh-fleet-0.1.0-macos-arm64.dmg", sha256: "a".repeat(64) },
    ]);
    const lines = content.trim().split("\n");
    expect(lines).toHaveLength(2);
    expect(lines[0]).toBe(`${"a".repeat(64)}  dsh-fleet-0.1.0-macos-arm64.dmg`);
    expect(lines[1]).toBe(`${"b".repeat(64)}  dsh-fleet-0.1.0-macos-x64.dmg`);
  });
});
