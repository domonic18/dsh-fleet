import { describe, expect, it } from "vitest";
import { HttpError } from "./errors.js";
import { enumValue, numberValue, parseJsonObject } from "./body.js";

describe("body value readers", () => {
  it("enumValue 接受白名单字符串，拒绝错类型与越界枚举", () => {
    const read = enumValue(["agent", "identity", "password"] as const);
    expect(read("password", "authMethod")).toBe("password");
    expect(read(undefined, "authMethod")).toBeUndefined();
    for (const bad of ["root", 1, null]) {
      expect(() => read(bad, "authMethod")).toThrow(HttpError);
      try {
        read(bad, "authMethod");
      } catch (error) {
        expect((error as HttpError).status).toBe(400);
      }
    }
  });

  it("numberValue 拒绝 NaN/Infinity 与字符串隐式转换", () => {
    expect(numberValue(22, "port")).toBe(22);
    expect(numberValue(undefined, "port")).toBeUndefined();
    for (const bad of ["22", true, Number.NaN, Number.POSITIVE_INFINITY]) {
      expect(() => numberValue(bad, "port")).toThrow(HttpError);
    }
  });

  it("parseJsonObject 复用 isRecord 拒绝数组与 null", () => {
    expect(() => parseJsonObject("[]")).toThrow(HttpError);
    expect(() => parseJsonObject("null")).toThrow(HttpError);
    expect(parseJsonObject('{"a":1}')).toEqual({ a: 1 });
  });
});
