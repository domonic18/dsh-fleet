import { describe, expect, it } from "vitest";
import { createRunnerInstaller, parseNodeMajor } from "./install.js";
import type { SshExec, SshExecResult } from "./ssh-exec.js";
import type { DeviceRecord } from "./types.js";

const device: DeviceRecord = { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z" };
const TOKEN = "a".repeat(64);

function result(code: number | null, stdout = "", stderr = ""): SshExecResult {
  return { code, stdout, stderr };
}

// 脚本化的假 ssh：按命令子串回应并记录调用次序
function fakeExec(handlers: [match: string, respond: () => SshExecResult][]) {
  const calls: string[] = [];
  const exec: SshExec = async (_alias, command) => {
    calls.push(command);
    for (const [match, respond] of handlers) {
      if (command.includes(match)) return respond();
    }
    return result(1, "", `未预期的命令：${command}`);
  };
  return { calls, exec };
}

const hostJson = (version: string, port = 8900, token = TOKEN) => JSON.stringify({ version, port, pid: 777, token, startedAt: "2026-12-31T00:00:00Z" });

describe("runner 自动安装", () => {
  it("版本合适且 healthz 应答：直接返回端口与令牌，不上传", async () => {
    const { calls, exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => result(0, hostJson("0.2.0"))],
      ["/api/healthz", () => result(0)],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => { throw new Error("不该读包"); } });
    await expect(installer.ensure(device)).resolves.toEqual({ port: 8900, token: TOKEN });
    expect(calls.some((command) => command.includes("mkdir"))).toBe(false);
  });

  it("未安装：检查 Node → 上传 → 启动 → 轮询 host.json 得端口", async () => {
    let started = false;
    const { calls, exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => (started ? result(0, hostJson("0.2.0", 8901)) : result(1))],
      ["/api/healthz", () => result(0)],
      ["mkdir -p", () => result(0)],
      ["nohup node", () => {
        started = true;
        return result(0);
      }],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("bundle-bytes"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).resolves.toEqual({ port: 8901, token: TOKEN });
    expect(calls.find((command) => command.includes("mkdir -p"))).toContain("cat > ");
    const startCommand = calls.find((command) => command.includes("nohup node")) ?? "";
    expect(startCommand).toContain("FLEET_RUNNER=1");
    // runner 的 PATH 末尾补常见安装位置：否则远端 Agent CLI（如 Homebrew 装的 claude）探测不到
    expect(startCommand).toContain('PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.volta/bin"');
  });

  it("旧版本 runner 存活（healthz 通）但版本不符：重新安装", async () => {
    let started = false;
    const { calls, exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => (started ? result(0, hostJson("0.2.0")) : result(0, hostJson("0.1.0")))],
      ["/api/healthz", () => result(0)],
      ["mkdir -p", () => result(0)],
      ["nohup node", () => {
        started = true;
        return result(0);
      }],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("b"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).resolves.toEqual({ port: 8900, token: TOKEN });
    expect(calls.some((command) => command.includes("mkdir"))).toBe(true);
  });

  it("host.json 在但 healthz 不应答（进程已死 / pid 被复用）：重装", async () => {
    let started = false;
    const { calls, exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => (started ? result(0, hostJson("0.2.0", 8900)) : result(0, hostJson("0.2.0", 8900)))],
      ["/api/healthz", () => (started ? result(0) : result(1))],
      ["mkdir -p", () => result(0)],
      ["nohup node", () => {
        started = true;
        return result(0);
      }],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("b"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).resolves.toEqual({ port: 8900, token: TOKEN });
    expect(calls.some((command) => command.includes("mkdir"))).toBe(true);
  });

  it("host.json 缺令牌（旧 runner）或端口不是合法整数：视作未安装", async () => {
    for (const stale of [JSON.stringify({ version: "0.2.0", port: 8900, pid: 777 }), JSON.stringify({ version: "0.2.0", port: 8900.5, pid: 777, token: TOKEN })]) {
      let started = false;
      const { calls, exec } = fakeExec([
        ["node --version", () => result(0, "v24.2.0\n")],
        ["cat ~/.dsh-fleet/runner/host.json", () => (started ? result(0, hostJson("0.2.0")) : result(0, stale))],
        ["/api/healthz", () => result(0)],
        ["mkdir -p", () => result(0)],
        ["nohup node", () => {
          started = true;
          return result(0);
        }],
      ]);
      const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("b"), sleep: () => Promise.resolve() });
      await expect(installer.ensure(device)).resolves.toEqual({ port: 8900, token: TOKEN });
      expect(calls.some((command) => command.includes("mkdir"))).toBe(true);
    }
  });

  it("远端没有 Node 或版本过低：502，不进入上传", async () => {
    const missing = createRunnerInstaller({ exec: (async () => result(1, "", "command not found")) as SshExec, version: "0.2.0" });
    await expect(missing.ensure(device)).rejects.toMatchObject({ status: 502 });
    const { exec } = fakeExec([["node --version", () => result(0, "v18.9.0\n")]]);
    const old = createRunnerInstaller({ exec, version: "0.2.0" });
    await expect(old.ensure(device)).rejects.toThrow("需要 ≥ 22");
  });

  it("启动后轮询不到就绪：报 last-run.log 位置", async () => {
    const { exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => result(1)],
      ["mkdir -p", () => result(0)],
      ["nohup node", () => result(0)],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("b"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).rejects.toThrow("last-run.log");
  });

  it("本机 runner 包未构建：明确提示 make runner-build", async () => {
    const { exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => result(1)],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => { throw new Error("ENOENT"); } });
    await expect(installer.ensure(device)).rejects.toThrow("make runner-build");
  });

  it("parseNodeMajor 识别 v 前缀与裸版本", () => {
    expect(parseNodeMajor("v24.2.0\n")).toBe(24);
    expect(parseNodeMajor("22.1.0")).toBe(22);
    expect(parseNodeMajor("not a version")).toBeUndefined();
  });

  it("PATH 里没有 node：命中 /opt/homebrew/bin/node，启动命令用绝对路径", async () => {
    const calls: string[] = [];
    let started = false;
    const exec: SshExec = async (_device, command) => {
      calls.push(command);
      if (command === "node --version") return result(127, "", "node: command not found");
      if (command === "/opt/homebrew/bin/node --version") return result(0, "v24.2.0\n");
      if (command.includes("nohup")) started = true;
      if (command.startsWith("cat ~/.dsh-fleet/runner/host.json")) return started ? result(0, hostJson("0.2.0", 8901)) : result(1);
      return result(0);
    };
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("bundle"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).resolves.toEqual({ port: 8901, token: TOKEN });
    expect(calls.find((command) => command.includes("nohup"))).toContain("nohup /opt/homebrew/bin/node ");
  });

  it("候选都不在：登录 shell 的 command -v node 兜底（含 nvm 等 profile 注入）", async () => {
    const calls: string[] = [];
    let started = false;
    const exec: SshExec = async (_device, command) => {
      calls.push(command);
      if (command.endsWith("--version")) return command.startsWith("/Users/me/.nvm/") ? result(0, "v22.9.0\n") : result(127);
      if (command === "zsh -lc 'command -v node'") return result(0, "/Users/me/.nvm/versions/node/v22.9.0/bin/node\n");
      if (command.includes("nohup")) started = true;
      if (command.startsWith("cat ~/.dsh-fleet/runner/host.json")) return started ? result(0, hostJson("0.2.0", 8902)) : result(1);
      return result(0);
    };
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("bundle"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).resolves.toEqual({ port: 8902, token: TOKEN });
    expect(calls.some((command) => command.includes("nohup /Users/me/.nvm/versions/node/v22.9.0/bin/node"))).toBe(true);
  });

  it("登录 shell 给出的路径含空格 / 特殊字符：拒绝采用", async () => {
    const exec: SshExec = async (_device, command) => {
      if (command.endsWith("--version")) return result(127);
      if (command.endsWith("-lc 'command -v node'")) return result(0, "/tmp/evil node; rm -rf ~\n");
      return result(1);
    };
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("bundle") });
    await expect(installer.ensure(device)).rejects.toMatchObject({ status: 502 });
  });

  it("版本过低报 502 并带当前版本；完全找不到报 502 并给出排查提示", async () => {
    const low: SshExec = async () => result(0, "v18.20.0\n");
    const lowInstaller = createRunnerInstaller({ exec: low, version: "0.2.0" });
    await expect(lowInstaller.ensure(device)).rejects.toThrow("版本过低");
    await expect(lowInstaller.ensure(device)).rejects.toThrow("v18.20.0");

    const none: SshExec = async () => result(127);
    const noneInstaller = createRunnerInstaller({ exec: none, version: "0.2.0" });
    await expect(noneInstaller.ensure(device)).rejects.toThrow("未检测到 Node.js");
  });

  it("ssh 认证 / 连接失败（退出码 255）单独报出原始原因，不当作没装 node", async () => {
    const denied: SshExec = async () => result(255, "", "deadwalk@host: Permission denied (publickey).\n");
    const deniedInstaller = createRunnerInstaller({ exec: denied, version: "0.2.0" });
    await expect(deniedInstaller.ensure(device)).rejects.toThrow("SSH 认证或连接失败：deadwalk@host: Permission denied (publickey).");

    const hostKey: SshExec = async () => result(255, "", "Host key verification failed.\n");
    const hostKeyInstaller = createRunnerInstaller({ exec: hostKey, version: "0.2.0" });
    await expect(hostKeyInstaller.ensure(device)).rejects.toThrow("Host key verification failed.");

    // 远端 shell 找不到命令（127）不是 ssh 失败
    const calls: string[] = [];
    const exec: SshExec = async (_device, command) => {
      calls.push(command);
      if (command === "node --version") return result(127, "", "zsh: command not found: node");
      return result(1);
    };
    const missing = createRunnerInstaller({ exec, version: "0.2.0" });
    await expect(missing.ensure(device)).rejects.toThrow("未检测到 Node.js");
    expect(calls.length).toBeGreaterThan(1);
  });

  it("本机没有 ssh 可执行文件（spawn ENOENT）：明确报本机问题，不绕完 7 次探测才说远端没装 node", async () => {
    const exec: SshExec = async () => result(null, "", "Error: spawn ssh ENOENT");
    const installer = createRunnerInstaller({ exec, version: "0.2.0" });
    await expect(installer.ensure(device)).rejects.toThrow("本机未找到 ssh 命令");
  });
});
