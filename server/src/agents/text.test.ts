import { describe, expect, it } from "vitest";
import { firstLine, stripAnsi, summarize, truncate } from "./text.js";

describe("text helpers", () => {
  it("truncate appends an ellipsis only past the limit", () => {
    expect(truncate("hello", 5)).toBe("hello");
    expect(truncate("hello!", 5)).toBe("hello…");
    expect(truncate(null, 3)).toBe("");
  });

  it("firstLine picks the first non-empty line", () => {
    expect(firstLine("\n\n  first line  \nsecond", 50)).toBe("first line");
    expect(firstLine("x".repeat(20), 5)).toBe("xxxxx…");
    expect(firstLine("", 5)).toBe("");
  });

  it("stripAnsi 剥掉颜色、光标与 OSC 序列；截断的转义不吞掉后面的内容", () => {
    expect(stripAnsi("\u001B[32mok\u001B[0m")).toBe("ok");
    expect(stripAnsi("a\u001B[2Kb\u001B[1;31Hc")).toBe("abc");
    expect(stripAnsi("\u001B]0;title\u0007x\u001B]2;t\u001B\\y")).toBe("xy");
    expect(stripAnsi("tail\u001B]0;cut-off")).toBe("tail0;cut-off");
    expect(stripAnsi("\u001B[32")).toBe("\u001B[32");
    expect(stripAnsi("plain")).toBe("plain");
  });

  it("summarize stringifies objects and handles cycles", () => {
    expect(summarize({ a: 1 })).toBe('{"a":1}');
    expect(summarize("plain")).toBe("plain");
    expect(summarize(undefined)).toBe("");
    const cyclic: Record<string, unknown> = {};
    cyclic.self = cyclic;
    expect(summarize(cyclic)).toBe("[object Object]");
  });
});
