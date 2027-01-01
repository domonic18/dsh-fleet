import { gzipSync } from "node:zlib";

export type Region = "feishu" | "lark";

const ACCOUNTS: Record<Region, string> = {
  feishu: "https://accounts.feishu.cn",
  lark: "https://accounts.larksuite.com",
};

export const BOT_NAME = "DSH Fleet";

// v1 最小集：发消息、原地更新消息、收私聊消息；卡片回调不申请（lark-cli 收不到 card.action.trigger）
const SCOPES = ["im:message:send_as_bot", "im:message:update", "im:message.p2p_msg:readonly"];
const EVENTS = ["im.message.receive_v1"];

export interface RegistrationSession {
  deviceCode: string;
  verificationUrl: string;
  expiresAt: number;
  intervalSec: number;
  region: Region;
  // Lark 国际版：先向飞书 accounts 发起，轮询发现 tenant_brand=lark 后改轮询 Lark
  pollRegion: Region;
}

export type PollOutcome =
  | { status: "pending"; intervalSec: number; switchToLark?: boolean }
  | { status: "expired" }
  | { status: "denied"; message: string }
  | { status: "error"; message: string }
  | {
      status: "completed";
      appId: string;
      appSecret: string;
      brand: Region;
      ownerOpenId?: string;
      ownerName?: string;
      tenantName?: string;
    };

export interface RegisterOptions {
  fetch?: typeof globalThis.fetch;
  now?(): number;
}

function text(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

function addons(): string {
  const json = JSON.stringify({ preset: false, scopes: { tenant: SCOPES }, events: { items: { tenant: EVENTS } } });
  return gzipSync(Buffer.from(json, "utf8")).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function post(region: Region, params: Record<string, string>, fetchFn: typeof globalThis.fetch): Promise<{ status: number; body: Record<string, unknown>; raw: string }> {
  const response = await fetchFn(`${ACCOUNTS[region]}/oauth/v1/app/registration`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(params).toString(),
    redirect: "error",
    signal: AbortSignal.timeout(15_000),
  });
  const raw = await response.text();
  let body: Record<string, unknown> = {};
  try {
    body = JSON.parse(raw) as Record<string, unknown>;
  } catch {
    /* 非 JSON 响应按原文报 */
  }
  return { status: response.status, body, raw };
}

export async function beginRegistration(options: RegisterOptions = {}): Promise<RegistrationSession> {
  const fetchFn = options.fetch ?? globalThis.fetch;
  const now = options.now ?? ((): number => Date.now());
  try {
    await post("feishu", { action: "init" }, fetchFn);
  } catch {
    /* init 是预热，失败不挡 begin */
  }
  const { status, body, raw } = await post(
    "feishu",
    { action: "begin", archetype: "PersonalAgent", auth_method: "client_secret", request_user_info: "open_id" },
    fetchFn,
  );
  const deviceCode = text(body.device_code);
  const rawUrl = text(body.verification_uri_complete) ?? text(body.verification_uri);
  if (status >= 400 || deviceCode === undefined || rawUrl === undefined) throw new Error(`扫码创建失败（HTTP ${String(status)}）：${raw.slice(0, 200)}`);
  const url = new URL(rawUrl);
  if (body.verification_uri_complete === undefined && text(body.user_code) !== undefined) url.searchParams.set("user_code", text(body.user_code) ?? "");
  url.searchParams.set("from", "sdk");
  url.searchParams.set("source", "node-sdk/dsh-fleet");
  url.searchParams.set("tp", "sdk");
  url.searchParams.set("name", BOT_NAME);
  url.searchParams.set("desc", `Ask ${BOT_NAME} from Feishu or Lark.`);
  url.searchParams.set("addons", addons());
  // 不传 createOnly=true：该参数在飞书 launcher 页对应 ugc_hide_select（隐藏「选择已有应用」）；缺省时新建/选已有都展示，addons 仍会合并进所选应用
  return {
    deviceCode,
    verificationUrl: url.toString(),
    expiresAt: now() + Number(body.expires_in ?? body.expire_in ?? 600) * 1000,
    intervalSec: Number(body.interval ?? 5),
    region: "feishu",
    pollRegion: "feishu",
  };
}

export async function pollRegistration(session: RegistrationSession, options: RegisterOptions = {}): Promise<PollOutcome> {
  const fetchFn = options.fetch ?? globalThis.fetch;
  const now = options.now ?? ((): number => Date.now());
  const { status, body } = await post(session.pollRegion, { action: "poll", device_code: session.deviceCode }, fetchFn);
  const error = text(body.error);
  if (error === "expired_token" || now() >= session.expiresAt) return { status: "expired" };
  if (error === "access_denied") return { status: "denied", message: text(body.error_description) ?? text(body.msg) ?? "用户拒绝了创建" };
  const waiting = error === "authorization_pending" || error === "slow_down";
  const userInfo = (body.user_info ?? {}) as Record<string, unknown>;
  const brand = text(userInfo.tenant_brand)?.toLowerCase();
  const code = typeof body.code === "number" ? body.code : 0;
  if (!waiting && (error !== undefined || status >= 400 || code !== 0)) {
    return { status: "error", message: error ?? `HTTP ${String(status)} · ${text(body.msg) ?? ""}` };
  }
  if (brand === "lark" && session.pollRegion === "feishu") {
    // 国际版：改向 Lark accounts 轮询，device_code 不变
    return { status: "pending", intervalSec: session.intervalSec, switchToLark: true };
  }
  if (!waiting) {
    const appId = text(body.client_id);
    const appSecret = text(body.client_secret);
    const ownerOpenId = text(userInfo.open_id);
    const ownerName = text(userInfo.name);
    const tenantName = text(userInfo.tenant_name) ?? text(body.tenant_name);
    if (appId !== undefined && appSecret !== undefined) {
      return {
        status: "completed",
        appId,
        appSecret,
        brand: brand === "lark" ? "lark" : session.region,
        ...(ownerOpenId === undefined ? {} : { ownerOpenId }),
        ...(ownerName === undefined ? {} : { ownerName }),
        ...(tenantName === undefined ? {} : { tenantName }),
      };
    }
  }
  return { status: "pending", intervalSec: session.intervalSec + (error === "slow_down" ? 5 : 0) };
}

export function switchToLark(session: RegistrationSession): RegistrationSession {
  return { ...session, pollRegion: "lark", region: "lark" };
}
