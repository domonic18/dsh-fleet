import { describe, expect, it } from "vitest";
import { createCommandVersionProbe, parseVersionOutput } from "./command-version.js";
import type { ProbeProcess, SpawnFn } from "./probe-process.js";

class FakeProcess implements ProbeProcess {
  stdinEnded = false;
  dataListeners: ((chunk: string) => void)[] = [];
  errorListeners: ((error: Error) => void)[] = [];
  closeListeners: (() => void)[] = [];
  exitCode: number | null = null;
  signalCode: NodeJS.Signals | null = null;

  stdin = {
    write: () => undefined,
    end: () => {
      this.stdinEnded = true;
    },
  };
  stdout = {
    setEncoding: () => undefined,
    on: (_event: "data", listener: (chunk: string) => void) => {
      this.dataListeners.push(listener);
    },
  };

  on(event: "error", listener: (error: Error) => void): unknown;
  on(event: "close", listener: () => void): unknown;
  on(event: string, listener: ((error: Error) => void) | (() => void)): unknown {
    if (event === "error") this.errorListeners.push(listener as (error: Error) => void);
    else this.closeListeners.push(listener as () => void);
    return undefined;
  }

  kill(): void {}

  exit(code: number | null, output = ""): void {
    this.exitCode = code;
    for (const listener of this.dataListeners) listener(output);
    for (const listener of this.closeListeners) listener();
  }
}

function setup(): { probe: ReturnType<typeof createCommandVersionProbe>; procs: FakeProcess[]; spawns: { command: string; args: string[] }[] } {
  const procs: FakeProcess[] = [];
  const spawns: { command: string; args: string[] }[] = [];
  const spawn: SpawnFn = (command, args) => {
    const proc = new FakeProcess();
    procs.push(proc);
    spawns.push({ command, args });
    return proc;
  };
  return { probe: createCommandVersionProbe({ spawn, timeoutMs: 50 }), procs, spawns };
}

describe("parseVersionOutput", () => {
  it("extracts the first version token from claude / codex / dsh style output", () => {
    expect(parseVersionOutput("2.1.123 (Claude Code)\n")).toBe("2.1.123");
    expect(parseVersionOutput("codex-cli 0.180.0\n")).toBe("0.180.0");
    expect(parseVersionOutput("0.3.0-rc.4\n")).toBe("0.3.0-rc.4");
    expect(parseVersionOutput("\n  claude 1.2.3-beta.1  \n")).toBe("1.2.3-beta.1");
  });

  it("returns undefined when no version token is present", () => {
    expect(parseVersionOutput("")).toBeUndefined();
    expect(parseVersionOutput("command not found\n")).toBeUndefined();
  });
});

describe("command version probe", () => {
  it("spawns `<command> --version` and resolves the parsed version", async () => {
    const { probe, procs, spawns } = setup();
    const pending = probe.version("claude");
    expect(spawns).toEqual([{ command: "claude", args: ["--version"] }]);
    const proc = procs[0];
    if (proc === undefined) throw new Error("进程未启动");
    proc.exit(0, "2.1.123 (Claude Code)\n");
    await expect(pending).resolves.toBe("2.1.123");
    expect(proc.stdinEnded).toBe(true);

    const codexPending = probe.version("codex");
    procs[1]?.exit(0, "codex-cli 0.180.0\n");
    await expect(codexPending).resolves.toBe("0.180.0");
  });

  it("rejects on non-zero exit, unparseable output, spawn error and timeout", async () => {
    const { probe, procs } = setup();
    const nonZero = probe.version("claude");
    procs[0]?.exit(1, "boom");
    await expect(nonZero).rejects.toThrow("--version 退出码 1");

    const junk = probe.version("claude");
    procs[1]?.exit(0, "no version here");
    await expect(junk).rejects.toThrow("--version 输出无法识别");

    const errored = probe.version("claude");
    procs[2]?.errorListeners.forEach((listener) => listener(new Error("ENOENT")));
    await expect(errored).rejects.toThrow("ENOENT");

    const timedOut = probe.version("claude");
    await expect(timedOut).rejects.toThrow("版本探测超时");
    expect(procs[3]?.stdinEnded).toBe(true);
  });

  it("rejects when spawn throws synchronously", async () => {
    const probe = createCommandVersionProbe({
      spawn: () => {
        throw new Error("spawn failed");
      },
    });
    await expect(probe.version("claude")).rejects.toThrow("spawn failed");
  });

  it("caches successful probes per command until TTL expiry", async () => {
    let clock = 1000;
    const procs: FakeProcess[] = [];
    const timed = createCommandVersionProbe({
      spawn: () => {
        const proc = new FakeProcess();
        procs.push(proc);
        return proc;
      },
      now: () => clock,
      timeoutMs: 50,
    });
    const first = timed.version("dsh");
    procs[0]?.exit(0, "0.3.0-rc.4\n");
    await expect(first).resolves.toBe("0.3.0-rc.4");
    await expect(timed.version("dsh")).resolves.toBe("0.3.0-rc.4");
    expect(procs).toHaveLength(1);
    clock += 11 * 60 * 1000;
    const refreshed = timed.version("dsh");
    procs[1]?.exit(0, "0.3.0-rc.5\n");
    await expect(refreshed).resolves.toBe("0.3.0-rc.5");
    expect(procs).toHaveLength(2);
  });

  it("single-flights concurrent probes and does not cache failures", async () => {
    const { probe, procs } = setup();
    const first = probe.version("claude");
    const second = probe.version("claude");
    expect(procs).toHaveLength(1);
    procs[0]?.exit(0, "2.1.123 (Claude Code)\n");
    await expect(first).resolves.toBe("2.1.123");
    await expect(second).resolves.toBe("2.1.123");

    const failing = probe.version("codex");
    procs[1]?.errorListeners.forEach((listener) => listener(new Error("spawn EACCES")));
    await expect(failing).rejects.toThrow("spawn EACCES");
    const retried = probe.version("codex");
    expect(procs).toHaveLength(3);
    procs[2]?.exit(0, "codex-cli 0.180.0\n");
    await expect(retried).resolves.toBe("0.180.0");
  });
});
