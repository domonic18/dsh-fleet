import { request as httpRequest } from "node:http";
import type { IncomingHttpHeaders } from "node:http";
import type { Readable } from "node:stream";

export interface ChannelResponse {
  status: number;
  text: string;
}

export interface ChannelStream {
  status: number;
  headers: IncomingHttpHeaders;
  stream: Readable;
}

// 通道失败分两类：连接级（runner 已退出 / 转发断掉，重连可恢复）与超时（远端处理慢，重连无益）
export class ChannelError extends Error {
  constructor(message: string, readonly connection: boolean) {
    super(message);
    this.name = "ChannelError";
  }
}

const CONNECTION_CODES = new Set(["ECONNREFUSED", "ECONNRESET", "EPIPE", "ENOTCONN", "ECONNABORTED"]);
const DEFAULT_TIMEOUT_MS = 5000;
export const MAX_CHANNEL_RESPONSE_BYTES = 64 * 1024 * 1024;

function classify(error: unknown): ChannelError {
  const code = (error as NodeJS.ErrnoException).code;
  const message = error instanceof Error ? error.message : String(error);
  return new ChannelError(message, (typeof code === "string" && CONNECTION_CODES.has(code)) || message === "socket hang up");
}

export interface DeviceChannel {
  // body 是已序列化的 JSON 文本；timeoutMs 是套接字空闲超时（无字节流动才计时）
  request(method: string, path: string, body?: string, timeoutMs?: number): Promise<ChannelResponse>;
  // GET 流（SSE / 附件与图片二进制）：逐帧或逐块透传，不做整段缓冲、不设超时
  stream(path: string): Promise<ChannelStream>;
}

// 设备通道：本机到远端 runner 的请求面。生产实现走 SSH 转发的回环端口，测试可直连任意实例
export function createHttpChannel(port: number, token?: string): DeviceChannel {
  const headers = (extra: Record<string, string>): Record<string, string> => ({
    host: `127.0.0.1:${port}`,
    ...(token === undefined ? {} : { "x-fleet-token": token }),
    ...extra,
  });
  return {
    request(method, path, body, timeoutMs = DEFAULT_TIMEOUT_MS) {
      return new Promise((resolve, reject) => {
        // 远端同样只认回环 Host；POST 强制 JSON 的安全模型与本机一致
        const request = httpRequest(
          { hostname: "127.0.0.1", port, method, path, headers: headers(body === undefined ? {} : { "content-type": "application/json" }) },
          (response) => {
            let text = "";
            let bytes = 0;
            let finished = false;
            response.setEncoding("utf8");
            response.on("data", (chunk: string) => {
              if (finished) return;
              bytes += Buffer.byteLength(chunk);
              if (bytes > MAX_CHANNEL_RESPONSE_BYTES) {
                finished = true;
                response.destroy();
                reject(new ChannelError("设备通道响应超过大小上限", false));
                return;
              }
              text += chunk;
            });
            response.on("end", () => {
              if (finished) return;
              finished = true;
              resolve({ status: response.statusCode ?? 0, text });
            });
            response.on("error", (error) => {
              if (finished) return;
              finished = true;
              reject(classify(error));
            });
          },
        );
        request.on("error", (error) => reject(classify(error)));
        // 转发断开时不能让 healthz 轮询挂在一条永不返回的请求上
        request.setTimeout(timeoutMs, () => request.destroy(new Error("设备通道请求超时")));
        request.end(body);
      });
    },
    stream(path) {
      return new Promise((resolve, reject) => {
        const request = httpRequest({ hostname: "127.0.0.1", port, method: "GET", path, headers: headers({}) }, (response) => {
          resolve({ status: response.statusCode ?? 0, headers: response.headers, stream: response });
        });
        request.on("error", (error) => reject(classify(error)));
        request.end();
      });
    },
  };
}
