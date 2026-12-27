import { describe, expect, it } from "vitest";
import { decodeResponse, DshRpcError, encodeRequest } from "./envelope.js";

describe("encodeRequest", () => {
  it("wraps args in the client-request envelope", () => {
    const request = encodeRequest("session/create", { request: { cwd: "/tmp" } });
    expect(request.type).toBe("client-request");
    expect(request.method).toBe("session/create");
    expect(request.rpcId).toMatch(/^[0-9a-f-]{36}$/);
    expect(request.payload).toEqual({ args: { request: { cwd: "/tmp" } } });
  });

  it("passes empty args for no-arg methods", () => {
    expect(encodeRequest("models/catalog", {}).payload).toEqual({ args: {} });
  });

  it("generates unique rpcIds", () => {
    expect(encodeRequest("a/b", {}).rpcId).not.toBe(encodeRequest("a/b", {}).rpcId);
  });
});

describe("decodeResponse", () => {
  it("unwraps ok responses", () => {
    const text = JSON.stringify({
      type: "server-response",
      rpcId: "r1",
      result: { ok: true, value: { accepted: true } },
    });
    expect(decodeResponse(text)).toEqual({ value: { accepted: true } });
  });

  it("throws DshRpcError with code and details on ok:false", () => {
    const text = JSON.stringify({
      type: "server-response",
      rpcId: "r1",
      result: {
        ok: false,
        error: { code: "session/not-found", message: "no such session", details: { sessionId: "s1" } },
      },
    });
    try {
      decodeResponse(text);
      expect.unreachable("应当抛错");
    } catch (error) {
      expect(error).toBeInstanceOf(DshRpcError);
      const rpcError = error as DshRpcError;
      expect(rpcError.code).toBe("session/not-found");
      expect(rpcError.message).toContain("no such session");
      expect(rpcError.details).toEqual({ sessionId: "s1" });
    }
  });

  it("rejects non-JSON and malformed envelopes", () => {
    expect(() => decodeResponse("not json")).toThrow(DshRpcError);
    expect(() => decodeResponse(JSON.stringify({ type: "other" }))).toThrow(DshRpcError);
  });
});
