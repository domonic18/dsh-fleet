import { describe, expect, it } from "vitest";
import { AGENT_KINDS, AGENT_KIND_SPECS, kindSpec } from "./kinds.js";

describe("AGENT_KIND_SPECS 完整性约束", () => {
  it("IM forbiddenModes 全部属于该 kind 档位，safeMode 也在档位内且不在禁止集", () => {
    for (const kind of AGENT_KINDS) {
      const { permissionModes, imPolicy } = kindSpec(kind);
      for (const forbidden of imPolicy.forbiddenModes) expect(permissionModes).toContain(forbidden);
      if (imPolicy.safeMode !== undefined) {
        expect(permissionModes).toContain(imPolicy.safeMode);
        expect(imPolicy.forbiddenModes).not.toContain(imPolicy.safeMode);
      }
    }
  });

  it("提权档位表派生后恰好覆盖当前四类 kind 的禁档", () => {
    const forbidden = new Set(AGENT_KINDS.flatMap((k) => AGENT_KIND_SPECS[k].imPolicy.forbiddenModes));
    expect(forbidden).toEqual(new Set(["bypassPermissions", "full-access"]));
  });
});
