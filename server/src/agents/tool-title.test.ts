import { describe, expect, it } from "vitest";
import { changedPathsTitle, toolTitle } from "./tool-title.js";

describe("toolTitle", () => {
  it("picks the most telling argument per known tool", () => {
    expect(toolTitle("Bash", { command: "echo hi\n# tail" })).toBe("echo hi");
    expect(toolTitle("Read", { file_path: "/w/a.ts" })).toBe("/w/a.ts");
    expect(toolTitle("NotebookEdit", { notebook_path: "/w/nb.ipynb" })).toBe("/w/nb.ipynb");
    expect(toolTitle("Grep", { pattern: "todo", path: "/w" })).toBe("todo");
    expect(toolTitle("WebFetch", { url: "https://example.invalid", prompt: "x" })).toBe("https://example.invalid");
  });

  it("falls back to the tool name when the telling argument is missing", () => {
    expect(toolTitle("Bash", { cmd: "ls" })).toBe("Bash");
    expect(toolTitle("Bash", { command: "   " })).toBe("Bash");
    expect(toolTitle("Bash", "not an object")).toBe("Bash");
    expect(toolTitle("TodoWrite", { todos: [{ content: "x" }] })).toBe("TodoWrite");
    expect(toolTitle("Edit", null)).toBe("Edit");
  });

  it("uses common keys for unknown tools and caps the length", () => {
    expect(toolTitle("mcp__srv__read", { path: "/w/a.md" })).toBe("/w/a.md");
    expect(toolTitle("mcp__srv__search", { query: "fleet" })).toBe("fleet");
    expect(toolTitle("custom", { command: "x".repeat(300) })).toHaveLength(101);
  });
});

describe("changedPathsTitle", () => {
  it("lists changed paths in order", () => {
    expect(changedPathsTitle([{ path: "a.ts" }, { path: "b.md" }, {}, null])).toBe("a.ts, b.md");
    expect(changedPathsTitle("nope")).toBeUndefined();
    expect(changedPathsTitle([{ kind: { type: "add" } }])).toBeUndefined();
  });
});
