import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { afterEach, describe, expect, it } from "vitest";
import { PACKAGE_VERSION, readAppCommit } from "./version.js";

const cleanups: (() => void)[] = [];

afterEach(() => {
  for (const cleanup of cleanups.splice(0)) cleanup();
});

function commitFile(content: string): URL {
  const dir = mkdtempSync(join(tmpdir(), "fleet-version-"));
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  const file = join(dir, ".deploy-commit");
  writeFileSync(file, content);
  return pathToFileURL(file);
}

describe("version", () => {
  it("版本号取自 package.json", () => {
    expect(PACKAGE_VERSION).toMatch(/^\d+\.\d+\.\d+/);
  });

  it("提交号：FLEET_COMMIT 优先，其次 .deploy-commit 的首段；认不出的不带", () => {
    const file = commitFile("ABC1234 2026-12-31T00:00:00Z\n");
    expect(readAppCommit({ FLEET_COMMIT: " deadbeef " }, file)).toBe("deadbeef");
    expect(readAppCommit({}, file)).toBe("abc1234");
    expect(readAppCommit({ FLEET_COMMIT: "xyz" }, file)).toBe("abc1234");
    expect(readAppCommit({}, commitFile("not-a-commit 2026"))).toBeUndefined();
    expect(readAppCommit({}, pathToFileURL(join(tmpdir(), "fleet-version-missing", ".deploy-commit")))).toBeUndefined();
  });
});
