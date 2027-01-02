import { describe, expect, it } from "vitest";
import { runCommand } from "./run-command.js";

describe("runCommand", () => {
  it("正常退出返回退出码、stdout/stderr 与 stdin 内容", async () => {
    const script = "process.stdin.on('data', d => process.stdout.write('got:' + d.toString())); process.stdin.on('end', () => { process.stderr.write('warn'); process.exit(3); });";
    const r = await runCommand(process.execPath, ["-e", script], { input: "hello" });
    expect(r.code).toBe(3);
    expect(r.stdout).toBe("got:hello");
    expect(r.stderr).toBe("warn");
  });

  it("输出严格封顶不超过上限（单块超大也不越界）", async () => {
    const script = "process.stdout.write('x'.repeat(200000));";
    const r = await runCommand(process.execPath, ["-e", script], { outputLimit: 64 });
    expect(r.stdout.length).toBe(64);
  });

  it("超时返回 null 并杀子进程", async () => {
    const r = await runCommand(process.execPath, ["-e", "setInterval(() => {}, 1000)"], { timeoutMs: 100 });
    expect(r.code).toBeNull();
  });

  it("命令不存在返回 null 与 stderr 错误信息且不挂起", async () => {
    const r = await runCommand("/no/such/binary-in-test", [], { timeoutMs: 500 });
    expect(r.code).toBeNull();
    expect(r.stderr).toContain("ENOENT");
  });
});
