import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { AGENT_KINDS, AGENT_KIND_SPECS, EFFORT_LEVELS, PERMISSION_MODES } from "./kinds.js";
import { META_KEYS } from "./timeline.js";

const catalogDart = readFileSync(new URL("../../../app/lib/client/dto_catalog.dart", import.meta.url), "utf8");
const timelineDart = readFileSync(new URL("../../../app/lib/state/timeline.dart", import.meta.url), "utf8");

function dartStringList(src: string): string[] {
  return [...src.matchAll(/'([^']+)'/g)].map((m) => m[1] as string);
}

function dartKindLists(src: string, constName: string): Record<string, string[]> {
  const start = src.indexOf(`const ${constName} = {`);
  if (start < 0) throw new Error(`找不到 Dart 常量 ${constName}`);
  const body = src.slice(start, src.indexOf("\n};", start));
  const out: Record<string, string[]> = {};
  for (const m of body.matchAll(/'([^']+)'\s*:\s*(?:<String>)?\[([^\]]*)\]/g)) {
    out[m[1] as string] = dartStringList(m[2] as string);
  }
  return out;
}

describe("服务端 ↔ Flutter 镜像常量一致（CLAUDE.md 卡口）", () => {
  it("META_KEYS ↔ timeline.dart metaKeys 顺序与元素完全一致", () => {
    const start = timelineDart.indexOf("const metaKeys = [");
    const body = timelineDart.slice(start, timelineDart.indexOf("];", start));
    expect(dartStringList(body)).toEqual(META_KEYS);
  });

  it("PERMISSION_MODES / EFFORT_LEVELS ↔ dto_catalog.dart 镜像完全一致且 kind 不多不少", () => {
    const perms = dartKindLists(catalogDart, "permissionModesByKind");
    const efforts = dartKindLists(catalogDart, "effortLevelsByKind");
    expect(Object.keys(perms).sort()).toEqual([...AGENT_KINDS].sort());
    expect(Object.keys(efforts).sort()).toEqual([...AGENT_KINDS].sort());
    expect(perms).toEqual(PERMISSION_MODES);
    expect(efforts).toEqual(EFFORT_LEVELS);
    for (const kind of AGENT_KINDS) {
      expect(perms[kind]).toEqual([...AGENT_KIND_SPECS[kind].permissionModes]);
    }
  });
});
