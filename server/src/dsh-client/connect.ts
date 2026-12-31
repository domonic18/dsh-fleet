import { DshRpcError } from "./envelope.js";

// 与 WS 升级超时同一量级：引擎半死时握手不能无限挂起
const CONNECT_TIMEOUT_MS = 10_000;

export async function connectPeer(port: number, token: string): Promise<string> {
  const url = `http://127.0.0.1:${port}/connect?token=${encodeURIComponent(token)}&interactions=none`;
  const signal = AbortSignal.timeout(CONNECT_TIMEOUT_MS);
  const response = await fetch(url, { redirect: "manual", signal }).catch((error: unknown) => {
    if (signal.aborted) throw new DshRpcError("client/timeout", "/connect 在宽限期内没有响应", undefined);
    throw error;
  });
  if (response.status !== 302) {
    throw new DshRpcError("client/connect-failed", `/connect 返回 ${response.status}`, await response.text());
  }
  const setCookies = response.headers.getSetCookie();
  const pair = setCookies[0]?.split(";")[0];
  if (pair === undefined || !pair.includes("=")) {
    throw new DshRpcError("client/connect-failed", "/connect 未下发 cookie", setCookies);
  }
  return pair;
}
