import { describe, expect, it } from "vitest";
import { extractDiff, firstDiffBlock, normalizeDiffBlock } from "./diff.js";

describe("extractDiff", () => {
  it("treats Write as whole-file addition", () => {
    expect(extractDiff("Write", { file_path: "/tmp/a.ts", content: "x\n" })).toEqual({
      path: "/tmp/a.ts",
      oldText: "",
      newText: "x\n",
    });
  });

  it("maps Edit to old/new replacement and MultiEdit to concatenated edits", () => {
    expect(extractDiff("Edit", { file_path: "a.ts", old_string: "a", new_string: "b" })).toEqual({
      path: "a.ts",
      oldText: "a",
      newText: "b",
    });
    expect(
      extractDiff("MultiEdit", {
        file_path: "a.ts",
        edits: [
          { old_string: "a", new_string: "b" },
          { old_string: "c", new_string: "d" },
          "junk",
        ],
      }),
    ).toEqual({ path: "a.ts", oldText: "a\nc", newText: "b\nd" });
  });

  it("returns undefined for other tools or malformed input", () => {
    expect(extractDiff("Bash", { file_path: "a", content: "x" })).toBeUndefined();
    expect(extractDiff("Write", { content: "x" })).toBeUndefined();
    expect(extractDiff("Write", { file_path: "a", content: "" })).toBeUndefined();
    expect(extractDiff("Edit", { file_path: "a", old_string: "", new_string: "" })).toBeUndefined();
    expect(extractDiff("MultiEdit", { file_path: "a", edits: [] })).toBeUndefined();
    expect(extractDiff("Edit", null)).toBeUndefined();
    expect(extractDiff("Edit", "text")).toBeUndefined();
  });

  it("caps each side at the limit", () => {
    const diff = extractDiff("Write", { file_path: "a", content: "x".repeat(20001) });
    expect(diff?.newText.length).toBe(20001);
    expect(diff?.newText.endsWith("…")).toBe(true);
  });
});

describe("ACP diff blocks", () => {
  it("accepts well-formed diff blocks only", () => {
    expect(normalizeDiffBlock({ type: "diff", path: "a.ts", oldText: "1", newText: "2" })).toEqual({
      path: "a.ts",
      oldText: "1",
      newText: "2",
    });
    expect(normalizeDiffBlock({ type: "diff", path: "a.ts", newText: "2" })).toEqual({ path: "a.ts", oldText: "", newText: "2" });
    expect(normalizeDiffBlock({ type: "diff", path: "", oldText: "1", newText: "2" })).toBeUndefined();
    expect(normalizeDiffBlock({ type: "text", text: "x" })).toBeUndefined();
    expect(normalizeDiffBlock({ type: "diff", path: "a.ts" })).toBeUndefined();
  });

  it("picks the first diff block from a content array", () => {
    const content = [{ type: "text", text: "edited" }, { type: "diff", path: "a.ts", oldText: "1", newText: "2" }];
    expect(firstDiffBlock(content)?.path).toBe("a.ts");
    expect(firstDiffBlock([{ type: "text", text: "x" }])).toBeUndefined();
    expect(firstDiffBlock("not-array")).toBeUndefined();
  });
});
