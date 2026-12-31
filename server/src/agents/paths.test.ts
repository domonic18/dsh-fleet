import { homedir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { normalizeWorkspacePath } from "./paths.js";

describe("normalizeWorkspacePath", () => {
  it("normalizes absolute paths and strips trailing slash", () => {
    expect(normalizeWorkspacePath("/tmp/project/")).toBe("/tmp/project");
    expect(normalizeWorkspacePath("/tmp/a/../b")).toBe("/tmp/b");
    expect(normalizeWorkspacePath("/")).toBe("/");
  });

  it("expands leading tilde to the service user's home", () => {
    expect(normalizeWorkspacePath("~")).toBe(homedir());
    expect(normalizeWorkspacePath("~/work")).toBe(join(homedir(), "work"));
    expect(normalizeWorkspacePath("~other/work")).toBeUndefined();
  });

  it("rejects relative paths, empty input and NUL bytes", () => {
    expect(normalizeWorkspacePath("tmp")).toBeUndefined();
    expect(normalizeWorkspacePath("")).toBeUndefined();
    expect(normalizeWorkspacePath("/tmp/\0x")).toBeUndefined();
    expect(normalizeWorkspacePath(undefined)).toBeUndefined();
  });
});
