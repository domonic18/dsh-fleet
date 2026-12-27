import { describe, expect, it } from "vitest";
import { decodeFrame, encodeFrame, MuxProtocolError } from "./mux-protocol.js";

describe("mux frame codec", () => {
  it("encodes open and cancel frames", () => {
    expect(JSON.parse(encodeFrame({ type: "open", streamId: "s1", endpoint: "session/follow", payload: { args: { request: {} } } }))).toEqual({
      type: "open",
      streamId: "s1",
      endpoint: "session/follow",
      payload: { args: { request: {} } },
    });
    expect(JSON.parse(encodeFrame({ type: "cancel", streamId: "s1" }))).toEqual({ type: "cancel", streamId: "s1" });
  });

  it("decodes item, error and end frames", () => {
    expect(decodeFrame(JSON.stringify({ type: "item", streamId: "s1", value: { type: "snapshot" } }))).toEqual({
      type: "item",
      streamId: "s1",
      value: { type: "snapshot" },
    });
    const error = decodeFrame(
      JSON.stringify({ type: "error", streamId: "s1", error: { code: "gateway/input-invalid", message: "bad" } }),
    );
    expect(error.type).toBe("error");
    expect(decodeFrame(JSON.stringify({ type: "end", streamId: "s1" }))).toEqual({ type: "end", streamId: "s1" });
  });

  it("rejects invalid frames", () => {
    expect(() => decodeFrame("nope")).toThrow(MuxProtocolError);
    expect(() => decodeFrame(JSON.stringify({ type: "item", value: 1 }))).toThrow(MuxProtocolError);
    expect(() => decodeFrame(JSON.stringify({ type: "mystery", streamId: "s1" }))).toThrow(MuxProtocolError);
    expect(() => decodeFrame(JSON.stringify({ type: "error", streamId: "s1", error: {} }))).toThrow(MuxProtocolError);
  });
});
