import { describe, expect, it } from "vitest";
import { createRunnerInstaller, parseNodeMajor } from "./install.js";
import type { SshExec, SshExecResult } from "./ssh-exec.js";
import type { DeviceRecord } from "./types.js";

const device: DeviceRecord = { id: "dev-1", name: "nas", sshHost: "nas", remoteDir: "~/work", addedAt: "2026-12-31T00:00:00Z" };

function result(code: number, stdout = "", stderr = ""): SshExecResult {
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

const hostJson = (version: string, port = 8900, pid = 777) => JSON.stringify({ version, port, pid, startedAt: "2026-12-31T00:00:00Z" });

describe("runner 自动安装", () => {
  it("版本合适且存活：直接返回端口，不上传", async () => {
    const { calls, exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => result(0, hostJson("0.2.0"))],
      ["kill -0 777", () => result(0)],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => { throw new Error("不该读包"); } });
    await expect(installer.ensure(device)).resolves.toBe(8900);
    expect(calls.some((command) => command.includes("mkdir"))).toBe(false);
  });

  it("未安装：检查 Node → 上传 → 启动 → 轮询 host.json 得端口", async () => {
    let started = false;
    const { calls, exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => (started ? result(0, hostJson("0.2.0", 8901, 888)) : result(1))],
      ["kill -0 888", () => result(0)],
      ["mkdir -p", () => result(0)],
      ["nohup node", () => {
        started = true;
        return result(0);
      }],
    ]);
    const installer = createRunnerInstaller({ exec, version: "0.2.0", readBundle: async () => Buffer.from("bundle-bytes"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).resolves.toBe(8901);
    expect(calls.find((command) => command.includes("mkdir -p"))).toContain("cat > ");
    expect(calls.find((command) => command.includes("nohup node"))).toContain("FLEET_RUNNER=1");
  });

  it("旧版本已死：重新安装；旧版本存活但版本不符同样重装", async () => {
    const { calls, exec } = fakeExec([
      ["node --version", () => result(0, "v24.2.0\n")],
      ["cat ~/.dsh-fleet/runner/host.json", () => result(0, hostJson("0.1.0"))],
      ["kill -0 777", () => result(0)],
      ["mkdir -p", () => result(0)],
      ["nohup node", () => result(0)],
    ]);
    let probes = 0;
    const countingExec: SshExec = async (alias, command, options) => {
      if (command.startsWith("cat")) {
        probes += 1;
        if (probes > 1) return result(0, hostJson("0.2.0", 8900, 999));
      }
      return exec(alias, command, options);
    };
    const aliveExec: SshExec = async (alias, command, options) => {
      if (command === "kill -0 999") return result(0);
      return countingExec(alias, command, options);
    };
    const installer = createRunnerInstaller({ exec: aliveExec, version: "0.2.0", readBundle: async () => Buffer.from("b"), sleep: () => Promise.resolve() });
    await expect(installer.ensure(device)).resolves.toBe(8900);
    expect(calls.some((command) => command.includes("mkdir"))).toBe(true);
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
});
