import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it } from "vitest";
import { cliFailure, createLarkCli } from "./cli.js";

const FIXTURE = fileURLToPath(new URL("./lark-fixture.mjs", import.meta.url));

const roots: string[] = [];
afterEach(() => {
  for (const key of Object.keys(process.env)) {
    if (key.startsWith("LARK_FX_")) delete process.env[key];
  }
  roots.length = 0;
});

function setup(): { logPath: string; cli: ReturnType<typeof createLarkCli>; log(): { args: string[]; stdin: string }[] } {
  const dir = mkdtempSync(join(tmpdir(), "fleet-lark-"));
  roots.push(dir);
  const logPath = join(dir, "calls.jsonl");
  process.env.LARK_FX_LOG = logPath;
  const log = (): { args: string[]; stdin: string }[] =>
    readFileSync(logPath, "utf8")
      .split("\n")
      .filter(Boolean)
      .map((line) => JSON.parse(line) as { args: string[]; stdin: string });
  return { logPath, cli: createLarkCli({ command: process.execPath, prefix: [FIXTURE] }), log };
}

describe("lark-cli 调用", () => {
  it("run：拿到退出码与 stdout；stdin 原样传入", async () => {
    const { cli, log } = setup();
    const listed = await cli.run(["profile", "list"]);
    expect(listed.code).toBe(0);
    expect(JSON.parse(listed.stdout)).toEqual([]);

    await cli.run(["profile", "add", "--app-secret-stdin"], { input: "secret-1\n" });
    const call = log().at(-1);
    expect(call?.args).toEqual(["profile", "add", "--app-secret-stdin"]);
    expect(call?.stdin).toBe("secret-1\n");
  });

  it("命令不存在：code 为 null，错误落在 stderr，不抛异常", async () => {
    const cli = createLarkCli({ command: "/no/such/lark-cli" });
    const result = await cli.run(["--version"]);
    expect(result.code).toBeNull();
    expect(result.stderr).toContain("ENOENT");
    expect(cliFailure("发送消息", result).message).toContain("发送消息失败");
  });

  it("超时：杀掉子进程并返回 null 退出码", async () => {
    const { cli } = setup();
    process.env.LARK_FX_EVENTS = "";
    const started = Date.now();
    const result = await cli.run(["event", "consume", "im.message.receive_v1"], { timeoutMs: 100 });
    expect(result.code).toBeNull();
    expect(Date.now() - started).toBeLessThan(5000);
  });

  it("spawn：长驻消费的 stdin 保持打开（lark-cli 把 stdin EOF 当退出信号）", async () => {
    const { cli } = setup();
    process.env.LARK_FX_EVENTS = "";
    const child = cli.spawn(["event", "consume", "im.message.receive_v1"]);
    try {
      expect(child.stdin?.writable).toBe(true);
      await new Promise((resolve) => setTimeout(resolve, 150));
      expect(child.exitCode).toBeNull();
      expect(child.signalCode).toBeNull();
    } finally {
      child.kill("SIGTERM");
    }
  });
});
