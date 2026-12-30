import { chromium, type Browser, type Locator, type Page } from "playwright";
import fs from "node:fs";
import path from "node:path";
import type { ConversationSnapshot } from "../../server/src/agents/conversation.js";
import type { CatalogItem, ConversationRecord, WorkspaceRecord } from "../../server/src/agents/types.js";

// 浏览器层 L3 走查的公共件：真实 Chromium + Flutter web 语义树 + 服务端 API。永不进 CI。
// 起一个隔离实例再跑（见 docs/arch/00 §6「L3 真机验收」）：
//   HOME=/tmp/fleet-l3/home PORT=8898 pnpm start；然后 pnpm exec tsx scripts/browser/<场景>.ts
export const BASE = process.env.URL ?? "http://127.0.0.1:8898";
export const OUT = process.env.OUT ?? "/tmp/fleet-browser";
const VIEWPORT = { width: 1600, height: 900 };
const POLL_MS = 200;

export interface SemNode {
  role: string;
  label: string;
  text: string;
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface Rig {
  browser: Browser;
  page: Page;
  errors: string[];
  // 页面发出的 API 请求里非 2xx 的响应：功能走查里它们几乎总意味着某一步静默失败了
  apiFailures: string[];
}

export interface AgentsState {
  workspaces: WorkspaceRecord[];
  conversations: ConversationRecord[];
  pendingRequests: Record<string, number>;
  catalog: CatalogItem[];
  home: string;
  dataDir: string;
}

export const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

export async function load(page: Page): Promise<void> {
  await page.goto(BASE, { waitUntil: "load" });
  await page.waitForSelector("flt-semantics-placeholder", { state: "attached", timeout: 60_000 });
  await sleep(1500);
  await page.evaluate(() => (document.querySelector("flt-semantics-placeholder") as HTMLElement | null)?.click());
  await page.waitForFunction(() => document.querySelectorAll("flt-semantics").length > 10, undefined, { timeout: 60_000 });
  await sleep(1200);
}

export async function open(): Promise<Rig> {
  fs.mkdirSync(OUT, { recursive: true });
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: VIEWPORT });
  const errors: string[] = [];
  const apiFailures: string[] = [];
  page.on("response", (response) => {
    if (!response.url().includes("/api/") || response.status() < 400) return;
    void response
      .text()
      .then((body) => apiFailures.push(`${response.request().method()} ${new URL(response.url()).pathname} → ${String(response.status())} ${body.slice(0, 160)}`))
      .catch(() => apiFailures.push(`${response.request().method()} ${new URL(response.url()).pathname} → ${String(response.status())}`));
  });
  page.on("pageerror", (error) => errors.push(`pageerror: ${error.message}`));
  page.on("console", (message) => {
    if (message.type() === "error") errors.push(`console: ${message.text().slice(0, 300)}`);
  });
  await load(page);
  return { browser, page, errors, apiFailures };
}

function collect(): SemNode[] {
  const out: SemNode[] = [];
  for (const element of Array.from(document.querySelectorAll("flt-semantics"))) {
    const rect = element.getBoundingClientRect();
    const text = (element.textContent ?? "").trim();
    const label = (element.getAttribute("aria-label") ?? "").trim();
    if (rect.width === 0 || rect.height === 0 || (text.length === 0 && label.length === 0)) continue;
    out.push({ role: element.getAttribute("role") ?? "", label, text, x: rect.x, y: rect.y, w: rect.width, h: rect.height });
  }
  return out;
}

export const nodes = (page: Page): Promise<SemNode[]> => page.evaluate(collect);

// 往 Flutter web 的输入框里打字。box 是按占位提示（aria-label）找到的定位器：输入框空着时才有提示，
// 框架真正吃进文本后提示就撤了。fill 只是直接改 DOM 值再派发 input 事件，页面焦点还停在别的输入框上时框架不认
// （DOM 有字、框架不知道）；所以先点一下拿到焦点，再看提示撤没撤，没撤就退回逐字敲键
export async function typeIntoField(page: Page, box: Locator, text: string): Promise<void> {
  const present = async (): Promise<boolean> => (await box.count()) > 0;
  const took = async (): Promise<boolean> => until(present, (found) => !found, 2500, "输入框吃到文本").then(() => true, () => false);
  for (let attempt = 1; ; attempt++) {
    await box.click();
    await sleep(300);
    await box.fill(text);
    if (await took()) return;
    await box.click();
    await sleep(300);
    await page.keyboard.type(text, { delay: 5 });
    if (await took()) return;
    if (attempt >= 3) {
      const state = await page.evaluate(() => ({
        active: `${document.activeElement?.tagName ?? ""}.${document.activeElement?.getAttribute("aria-label") ?? ""}.${document.activeElement?.getAttribute("role") ?? ""}`,
        areas: Array.from(document.querySelectorAll("textarea")).map((element) => {
          const rect = element.getBoundingClientRect();
          return {
            label: element.getAttribute("aria-label")?.slice(0, 14) ?? null,
            value: (element as HTMLTextAreaElement).value.slice(0, 16),
            focused: document.activeElement === element,
            rect: [Math.round(rect.x), Math.round(rect.y), Math.round(rect.width), Math.round(rect.height)],
          };
        }),
      }));
      throw new Error(`输入框没吃到文本（框架没接住输入）：${JSON.stringify(state)}`);
    }
  }
}

// 页面上所有文本域在 DOM 里的值：只有浏览器端写进去的内容在这里，Flutter 自己改的文本不同步到 DOM（排障用）
export const textareaValues = (page: Page): Promise<string[]> =>
  page.evaluate(() => Array.from(document.querySelectorAll("textarea")).map((element) => (element as HTMLTextAreaElement).value));

export const words = (node: SemNode): string => `${node.label}\n${node.text}`;
export const has = (node: SemNode, fragment: string): boolean => words(node).includes(fragment);
export const inTitleBar = (node: SemNode): boolean => node.y + node.h <= 37;
export const area = (node: SemNode): number => node.w * node.h;

export function smallest(list: SemNode[], match: (node: SemNode) => boolean): SemNode | undefined {
  return list.filter(match).sort((a, b) => area(a) - area(b))[0];
}

export async function until<T>(read: () => Promise<T>, ok: (value: T) => boolean, ms: number, what: string): Promise<T> {
  const deadline = Date.now() + ms;
  for (;;) {
    const value = await read();
    if (ok(value)) return value;
    if (Date.now() > deadline) throw new Error(`等待超时（${String(ms)}ms）：${what}`);
    await sleep(POLL_MS);
  }
}

// 真实鼠标点在面积最小的命中节点中心（同文本的父节点会拼接子孙文本，取最小的才是控件本身）
export async function clickWhere(page: Page, match: (node: SemNode) => boolean, settleMs = 700): Promise<SemNode> {
  const node = smallest(await nodes(page), match);
  if (node === undefined) throw new Error("找不到可点击的语义节点");
  await page.mouse.click(node.x + node.w / 2, node.y + node.h / 2);
  await sleep(settleMs);
  return node;
}

export const clickText = (page: Page, fragment: string, extra: (node: SemNode) => boolean = () => true): Promise<SemNode> =>
  clickWhere(page, (node) => has(node, fragment) && extra(node));

export async function shot(page: Page, name: string): Promise<void> {
  await page.screenshot({ path: path.join(OUT, `${name}.png`) });
}

export class Api {
  constructor(readonly base: string = BASE) {}

  private async call<T>(method: "GET" | "POST", pathname: string, body?: unknown): Promise<T> {
    const init: RequestInit = { method };
    if (method === "POST") {
      init.headers = { "content-type": "application/json" };
      init.body = JSON.stringify(body ?? {});
    }
    const response = await fetch(this.base + pathname, init);
    return (await response.json()) as T;
  }

  get<T>(pathname: string): Promise<T> {
    return this.call("GET", pathname);
  }

  post<T>(pathname: string, body?: unknown): Promise<T> {
    return this.call("POST", pathname, body);
  }

  state(): Promise<AgentsState> {
    return this.get<AgentsState>("/api/agents/state");
  }

  snapshot(conversationId: string): Promise<ConversationSnapshot> {
    return this.get<ConversationSnapshot>(`/api/agents/conversation?conversationId=${encodeURIComponent(conversationId)}`);
  }
}

export interface Reporter {
  check(name: string, ok: boolean, detail?: unknown): void;
  done(rig?: Rig): Promise<number>;
}

export function reporter(title: string): Reporter {
  const results: { name: string; ok: boolean; detail?: string }[] = [];
  return {
    check(name, ok, detail) {
      const text = detail === undefined ? "" : ` — ${typeof detail === "string" ? detail : JSON.stringify(detail)}`;
      results.push({ name, ok, detail: text.slice(3) });
      console.log(`${ok ? "PASS" : "FAIL"} ${name}${text}`);
    },
    async done(rig) {
      if (rig !== undefined) {
        // 页面脚本异常与控制台 error 是 release 构建里唯一能看见的崩溃信号（assert 被编译掉）
        const unique = Array.from(new Set(rig.errors));
        this.check("无页面脚本异常、无 console.error", unique.length === 0, unique.slice(0, 5));
        const failures = Array.from(new Set(rig.apiFailures));
        this.check("页面发出的 API 请求没有 4xx / 5xx", failures.length === 0, failures.slice(0, 5));
      }
      const failed = results.filter((result) => !result.ok);
      fs.writeFileSync(path.join(OUT, `${title}.json`), JSON.stringify(results, null, 2));
      console.log(`\n${title}：${String(results.length - failed.length)}/${String(results.length)} 通过，截图与结果在 ${OUT}`);
      return failed.length;
    },
  };
}
