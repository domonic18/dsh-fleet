import { describe, expect, it } from "vitest";
import { createEngineInfo } from "./info.js";
import type { EngineInfo } from "./info.js";

function fakeVersionProbe(result: { ok: true; version: string } | { ok: false; error: Error }): { probe: { version(command: string): Promise<string> }; calls: string[] } {
  const calls: string[] = [];
  return {
    calls,
    probe: {
      version: async (command) => {
        calls.push(command);
        if (result.ok) return result.version;
        throw result.error;
      },
    },
  };
}

describe("engine info", () => {
  it("resolves path, install source and version for the dsh command", async () => {
    const version = fakeVersionProbe({ ok: true, version: "0.3.0-rc.4" });
    const paths: string[] = [];
    const info = createEngineInfo({
      commandPath: (command) => {
        paths.push(command);
        return "/opt/homebrew/bin/dsh";
      },
      installSource: (path) => (path.startsWith("/opt/homebrew/") ? "Homebrew" : undefined),
      versionProbe: version.probe,
    });
    await expect(info()).resolves.toEqual({ path: "/opt/homebrew/bin/dsh", source: "Homebrew", version: "0.3.0-rc.4" });
    expect(paths).toEqual(["dsh"]);
    expect(version.calls).toEqual(["dsh"]);
  });

  it("returns empty and never spawns when the command is not on PATH", async () => {
    const version = fakeVersionProbe({ ok: true, version: "0.3.0-rc.4" });
    const info = createEngineInfo({ commandPath: () => undefined, versionProbe: version.probe });
    await expect(info()).resolves.toEqual({});
    expect(version.calls).toHaveLength(0);
  });

  it("keeps path and source but drops version when the probe fails", async () => {
    const version = fakeVersionProbe({ ok: false, error: new Error("--version 退出码 1") });
    const info = createEngineInfo({ commandPath: () => "/usr/local/bin/dsh", installSource: () => "Homebrew", versionProbe: version.probe });
    const result: EngineInfo = await info();
    expect(result).toEqual({ path: "/usr/local/bin/dsh", source: "Homebrew" });
    expect("version" in result).toBe(false);
  });

  it("omits source when the heuristic cannot tell", async () => {
    const info = createEngineInfo({ commandPath: () => "/tools/dsh", installSource: () => undefined, versionProbe: fakeVersionProbe({ ok: true, version: "1.0.0" }).probe });
    await expect(info()).resolves.toEqual({ path: "/tools/dsh", version: "1.0.0" });
  });
});
