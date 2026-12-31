import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { desktopHostFilePath, removeDesktopHostFileIfOwned, writeDesktopHostFile } from "./host-file.js";

const roots: string[] = [];
afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

function tempFile(): string {
  const dir = mkdtempSync(join(tmpdir(), "fleet-desktop-host-"));
  roots.push(dir);
  return join(dir, "nested", "host.json");
}

describe("桌面 host.json", () => {
  it("默认路径优先取 FLEET_HOST_FILE，否则落 HOME 下 desktop 目录", () => {
    expect(desktopHostFilePath({ FLEET_HOST_FILE: " /tmp/custom-host.json " })).toBe("/tmp/custom-host.json");
    expect(desktopHostFilePath({ HOME: "/home/u" })).toBe("/home/u/.dsh-fleet/desktop/host.json");
  });

  it("原子写入 0600 且不残留临时文件；旧 pid 的文件不被误删", () => {
    const file = tempFile();
    writeDesktopHostFile(file, 43210, "token-a", 111);
    const mode = statSync(file).mode & 0o777;
    expect(process.platform === "win32" || mode === 0o600).toBe(true);
    expect(readdirSync(join(file, ".."))).toEqual(["host.json"]);
    const parsed = JSON.parse(readFileSync(file, "utf8")) as { port: number; pid: number; token: string };
    expect(parsed).toMatchObject({ port: 43210, pid: 111, token: "token-a" });

    removeDesktopHostFileIfOwned(file, 222);
    expect(existsSync(file)).toBe(true);
    removeDesktopHostFileIfOwned(file, 111);
    expect(existsSync(file)).toBe(false);
  });

  it("文件内容损坏时按可清理残留处理", () => {
    const file = tempFile();
    writeDesktopHostFile(file, 1, "t", 5);
    writeFileSync(file, "{broken");
    removeDesktopHostFileIfOwned(file, 999);
    expect(existsSync(file)).toBe(false);
  });
});
