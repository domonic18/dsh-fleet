import type { IncomingMessage, ServerResponse } from "node:http";
import { describe, expect, it } from "vitest";
import { createRouteHandler } from "./route.js";

const request = { method: "POST" } as IncomingMessage;
const get = { method: "GET" } as IncomingMessage;
const response = {} as ServerResponse;
const query = new URLSearchParams("a=1");

describe("createRouteHandler", () => {
  it("dispatches by method + path and hands over request / response / query", async () => {
    const seen: unknown[] = [];
    const handler = createRouteHandler([["POST /api/x", async (call) => void seen.push(call)]]);
    await handler.handle(request, response, "/api/x", query);
    expect(seen).toEqual([{ request, response, query }]);
  });

  it("throws 404 for an unknown path and for a method mismatch", async () => {
    const handler = createRouteHandler([["POST /api/x", async () => undefined]]);
    await expect(handler.handle(request, response, "/api/y", query)).rejects.toMatchObject({ status: 404 });
    await expect(handler.handle(get, response, "/api/x", query)).rejects.toMatchObject({ status: 404 });
  });

  it("hands matching paths to the delegate before looking at its own table", async () => {
    const calls: string[] = [];
    const delegate = {
      matches: (pathname: string) => pathname.startsWith("/api/x/"),
      handler: { keys: [], handle: async (_request: IncomingMessage, _response: ServerResponse, pathname: string) => void calls.push(pathname) },
    };
    const handler = createRouteHandler([["GET /api/x", async () => void calls.push("own")]], delegate);
    await handler.handle(get, response, "/api/x/child", query);
    await handler.handle(get, response, "/api/x", query);
    expect(calls).toEqual(["/api/x/child", "own"]);
  });

  it("rejects a table with a duplicate method + path", () => {
    const entry = ["GET /api/x", async () => undefined] as const;
    expect(() => createRouteHandler([entry, entry])).toThrow(/重复/);
  });
});
