import { request as httpRequest } from "node:http";
import type { IncomingMessage } from "node:http";

export interface ChannelResponse {
  status: number;
  text: string;
}

export interface ChannelStream {
  status: number;
  headers: IncomingMessage["headers"];
  stream: IncomingMessage;
}

// 设备通道：本机到远端 runner 的请求面。生产实现走 SSH 转发的回环端口，测试可直连任意实例
export interface DeviceChannel {
  request(method: string, path: string, body?: unknown): Promise<ChannelResponse>;
  // GET 流（SSE / 附件与图片二进制）：逐帧或逐块透传，不做整段缓冲
  stream(path: string): Promise<ChannelStream>;
}

export function createHttpChannel(port: number): DeviceChannel {
  return {
    request(method, path, body) {
      return new Promise((resolve, reject) => {
        const payload = body === undefined ? undefined : JSON.stringify(body);
        const request = httpRequest(
          {
            hostname: "127.0.0.1",
            port,
            method,
            path,
            // 远端同样只认回环 Host；POST 强制 JSON 的安全模型与本机一致
            headers: { host: `127.0.0.1:${port}`, ...(payload === undefined ? {} : { "content-type": "application/json" }) },
          },
          (response) => {
            let text = "";
            response.setEncoding("utf8");
            response.on("data", (chunk: string) => {
              text += chunk;
            });
            response.on("end", () => {
              resolve({ status: response.statusCode ?? 0, text });
            });
          },
        );
        request.on("error", reject);
        // 转发断开时不能让 healthz 轮询挂在一条永不返回的请求上
        request.setTimeout(5000, () => request.destroy(new Error("设备通道请求超时")));
        request.end(payload);
      });
    },
    stream(path) {
      return new Promise((resolve, reject) => {
        const request = httpRequest({ hostname: "127.0.0.1", port, method: "GET", path, headers: { host: `127.0.0.1:${port}` } }, (response) => {
          resolve({ status: response.statusCode ?? 0, headers: response.headers, stream: response });
        });
        request.on("error", reject);
        request.end();
      });
    },
  };
}
