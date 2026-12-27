import { DshClient, type FollowValue, type ModelSelection } from "../server/src/dsh-client/client.js";
import { DEFAULT_DSH_HOME } from "../server/src/engine/home.js";
import { Engine } from "../server/src/engine/engine.js";

interface Options {
  text: string;
  dshHome: string;
  cwd: string;
  configure: boolean;
  timeoutMs: number;
  model: string | undefined;
}

function parseArgs(argv: string[]): Options {
  const options: Options = { text: "你好", dshHome: DEFAULT_DSH_HOME, cwd: process.cwd(), configure: false, timeoutMs: 120_000, model: undefined };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    const value = argv[i + 1];
    if (arg === "--text" && value !== undefined) {
      options.text = value;
      i++;
    } else if (arg === "--home" && value !== undefined) {
      options.dshHome = value;
      i++;
    } else if (arg === "--cwd" && value !== undefined) {
      options.cwd = value;
      i++;
    } else if (arg === "--timeout-s" && value !== undefined) {
      options.timeoutMs = Number(value) * 1000;
      i++;
    } else if (arg === "--model" && value !== undefined) {
      options.model = value;
      i++;
    } else if (arg === "--configure") {
      options.configure = true;
    } else {
      throw new Error(`未知参数：${arg}`);
    }
  }
  return options;
}

function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error("等帧超时")), ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

function printChunk(frame: FollowValue): number {
  if (frame.type !== "assistant-stream" || frame.frame.type !== "chunk") return 0;
  const chunk = (frame.frame as { chunk?: unknown }).chunk;
  if (chunk !== null && typeof chunk === "object" && typeof (chunk as { text?: unknown }).text === "string") {
    const text = (chunk as { text: string }).text;
    process.stdout.write(text);
    return text.length;
  }
  return 0;
}

function parseModel(spec: string): ModelSelection {
  const slash = spec.indexOf("/");
  if (slash <= 0 || slash === spec.length - 1) throw new Error(`--model 须为 provider/model：${spec}`);
  return { provider: spec.slice(0, slash), model: spec.slice(slash + 1) };
}

async function runChat(engine: Engine, options: Options): Promise<number> {
  const { port, token } = await engine.start();
  const client = await DshClient.connect(port, token);
  try {
    const session = await client.createSession({ cwd: options.cwd });
    console.log(`会话 ${session.sessionId}（cwd ${session.cwd ?? options.cwd}）`);
    if (options.model !== undefined) {
      const selected = await client.selectModel(session.sessionId, parseModel(options.model));
      console.log(`模型 ${selected.provider}/${selected.model}`);
    }
    const follow = client.follow(session.sessionId);
    await follow.next();
    await client.prompt(session.sessionId, options.text);

    const deadline = Date.now() + options.timeoutMs;
    let printed = 0;
    let turnEnd: { kind: string; message: string } | undefined;
    while (turnEnd === undefined) {
      if (Date.now() > deadline) throw new Error(`${options.timeoutMs / 1000}s 内 turn 未结束`);
      const { value, done } = await withTimeout(follow.next(), Math.max(deadline - Date.now(), 1_000));
      if (done === true) break;
      printed += printChunk(value);
      if (value.type === "event" && value.event.type === "turn/end") {
        const reason = (value.event.data as { reason?: { kind?: string; error?: { message?: string } } }).reason;
        turnEnd = { kind: reason?.kind ?? "unknown", message: reason?.error?.message ?? "" };
      }
    }
    if (printed > 0) process.stdout.write("\n");
    console.log(`turn/end: ${turnEnd?.kind ?? "无"}`);
    if (turnEnd?.kind === "error") {
      console.error(`\n回合失败：${turnEnd.message}`);
      console.error("请先配置模型凭据：npx tsx scripts/chat-smoke.ts --configure");
      console.error("默认路由无凭据时可用 --model provider/model 指定已配置的路由");
      return 2;
    }
    return 0;
  } finally {
    client.close();
  }
}

async function runConfigure(engine: Engine): Promise<void> {
  const { port, token } = await engine.start();
  console.log(`引擎已起（持久 DSH_HOME：${engine.home.dir}）`);
  console.log(`浏览器打开并在 Settings → Models 配置 DeepSeek 账号/API key：`);
  console.log(`  http://127.0.0.1:${port}/?token=${token}`);
  console.log("配置完成后 Ctrl+C 退出，凭据已落盘。");
  await new Promise<void>((resolve) => {
    process.once("SIGINT", () => resolve());
    process.once("SIGTERM", () => resolve());
  });
}

async function main() {
  const options = parseArgs(process.argv.slice(2));
  const engine = new Engine({ dshHome: options.dshHome });
  try {
    if (options.configure) {
      await runConfigure(engine);
      return;
    }
    process.exitCode = await runChat(engine, options);
  } finally {
    await engine.stop();
  }
}

main().catch((error) => {
  console.error(`chat-smoke: ${error instanceof Error ? error.message : String(error)}`);
  process.exit(1);
});
