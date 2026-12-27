import { createServer } from "node:http";

const PACKAGE_VERSION = "0.1.0";
const JSON_HEADERS = { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" } as const;

export function createFleetServer() {
  return createServer((request, response) => {
    const { pathname } = new URL(request.url ?? "/", "http://localhost");
    if (pathname === "/api/healthz") {
      response.writeHead(200, JSON_HEADERS);
      response.end(JSON.stringify({ ok: true, version: PACKAGE_VERSION }));
      return;
    }
    response.writeHead(404, JSON_HEADERS);
    response.end(JSON.stringify({ ok: false, error: "not found" }));
  });
}

export function listen(server: ReturnType<typeof createFleetServer>, port = 0) {
  return new Promise<URL>((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, "127.0.0.1", () => {
      const address = server.address();
      if (address === null || typeof address === "string") {
        reject(new Error("服务器未取得监听端口"));
        return;
      }
      resolve(new URL(`http://127.0.0.1:${address.port}`));
    });
  });
}
