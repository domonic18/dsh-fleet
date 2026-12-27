import { DshRpcError } from "./envelope.js";

export async function connectPeer(port: number, token: string): Promise<string> {
  const url = `http://127.0.0.1:${port}/connect?token=${encodeURIComponent(token)}&interactions=none`;
  const response = await fetch(url, { redirect: "manual" });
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
