import { afterEach, describe, expect, it } from "vitest";
import { createFleetServer, listen } from "./server.js";

const servers: ReturnType<typeof createFleetServer>[] = [];

async function start() {
  const server = createFleetServer();
  servers.push(server);
  const base = await listen(server);
  return { server, base };
}

afterEach(async () => {
  await Promise.all(servers.splice(0).map((server) => new Promise((resolve) => server.close(() => resolve(null)))));
});

describe("fleet server", () => {
  it("answers /api/healthz with ok and the package version", async () => {
    const { base } = await start();
    const response = await fetch(new URL("/api/healthz", base));
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(await response.json()).toEqual({ ok: true, version: "0.1.0" });
  });

  it("rejects unknown paths with 404 JSON", async () => {
    const { base } = await start();
    const response = await fetch(new URL("/api/unknown", base));
    expect(response.status).toBe(404);
    expect(await response.json()).toEqual({ ok: false, error: "not found" });
  });
});
