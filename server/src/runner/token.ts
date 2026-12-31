import { randomBytes, timingSafeEqual } from "node:crypto";

export const RUNNER_TOKEN_HEADER = "x-fleet-token";

export function newRunnerToken(): string {
  return randomBytes(32).toString("hex");
}

// runner 的回环端口在多用户主机上别的本地用户也能连：除 Host 校验外再认这个令牌（定长比较防时序侧信道）
export function tokenMatches(header: string | string[] | undefined, expected: string): boolean {
  if (typeof header !== "string") return false;
  const actual = Buffer.from(header);
  const want = Buffer.from(expected);
  return actual.length === want.length && timingSafeEqual(actual, want);
}
