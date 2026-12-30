import { createReadStream, existsSync, statSync } from "node:fs";
import type { IncomingMessage, ServerResponse } from "node:http";
import { extname, join, resolve, sep } from "node:path";
import { fail } from "./errors.js";

const CONTENT_TYPES: Record<string, string> = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript",
  ".mjs": "text/javascript",
  ".css": "text/css",
  ".json": "application/json",
  ".wasm": "application/wasm",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
  ".webp": "image/webp",
  ".ttf": "font/ttf",
  ".otf": "font/otf",
  ".woff": "font/woff",
  ".woff2": "font/woff2",
  ".map": "application/json",
  ".txt": "text/plain; charset=utf-8",
};

const NO_STORE_FILES = new Set(["index.html", "flutter_service_worker.js", "version.json", "flutter_bootstrap.js"]);

const MISSING_HINT = "未找到 Flutter 构建产物：请运行 make app-build 后重启服务\n";

export interface StaticHandler {
  handle(request: IncomingMessage, response: ServerResponse, pathname: string): void;
}

export function createStaticHandler(rootDir: string | undefined): StaticHandler {
  const root = rootDir === undefined ? undefined : resolve(rootDir);
  const available = root !== undefined && existsSync(root);
  return {
    handle(request, response, pathname) {
      if (root === undefined || !available) {
        response.writeHead(200, { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store" });
        response.end(MISSING_HINT);
        return;
      }
      const target = resolveTarget(root, pathname);
      if (target === undefined) {
        fail(response, 403, "禁止访问");
        return;
      }
      let isFile: boolean;
      try {
        isFile = statSync(target).isFile();
      } catch {
        isFile = false;
      }
      if (isFile) {
        streamFile(request, response, target);
        return;
      }
      if (extname(target) === "") {
        const indexPath = join(root, "index.html");
        if (existsSync(indexPath)) {
          streamFile(request, response, indexPath);
          return;
        }
      }
      fail(response, 404, "not found");
    },
  };
}

function resolveTarget(root: string, pathname: string): string | undefined {
  let decoded: string;
  try {
    decoded = decodeURIComponent(pathname);
  } catch {
    return undefined;
  }
  if (decoded.includes("\0")) {
    return undefined;
  }
  const segments = decoded.split("/").filter((segment) => segment.length > 0);
  if (segments.some((segment) => segment.startsWith("."))) {
    return undefined;
  }
  const target = resolve(join(root, ...segments));
  if (target !== root && !target.startsWith(`${root}${sep}`)) {
    return undefined;
  }
  return target;
}

function streamFile(request: IncomingMessage, response: ServerResponse, path: string): void {
  const extension = extname(path).toLowerCase();
  const base = path.slice(path.lastIndexOf(sep) + 1);
  response.writeHead(200, {
    "content-type": CONTENT_TYPES[extension] ?? "application/octet-stream",
    "cache-control": NO_STORE_FILES.has(base) ? "no-store" : "no-cache",
  });
  if ((request.method ?? "GET") === "HEAD") {
    response.end();
    return;
  }
  // 头已经发出去了，读不出来只能掐断连接；不挂 error 监听的话流错误是未捕获异常，会把服务进程连同 Agent 子进程一起带崩
  const stream = createReadStream(path);
  stream.on("error", () => response.destroy());
  stream.pipe(response);
}
