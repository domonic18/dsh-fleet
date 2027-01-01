import { createServer } from "node:http";
import type { Server } from "node:http";
import { afterEach, describe, expect, it } from "vitest";
import { createHttpChannel, MAX_CHANNEL_RESPONSE_BYTES } from "./channel.js";

const servers: Server[] = [];

afterEach(async () => {
  for (const server of servers.splice(0)) await new Promise((resolve) => server.close(() => resolve(undefined)));
});

describe("设备 HTTP 通道响应上限", () => {
  it("正常小响应原样返回，超大响应直接拒绝", async () => {
    let huge = false;
    const server = createServer((request, response) => {
      if (request.url === "/big") {
        huge = true;
        response.write(Buffer.alloc(MAX_CHANNEL_RESPONSE_BYTES + 1024, 120));
        response.end();
        return;
      }
      response.end(JSON.stringify({ ok: true }));
    });
    servers.push(server);
    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", () => resolve()));
    const address = server.address();
    if (address === null || typeof address === "string") throw new Error("无端口");
    const channel = createHttpChannel(address.port, "tok");
    expect((await channel.request("GET", "/ok")).text).toBe('{"ok":true}');
    await expect(channel.request("GET", "/big", undefined, 30_000)).rejects.toThrow("上限");
    expect(huge).toBe(true);
  }, 20_000);
});
