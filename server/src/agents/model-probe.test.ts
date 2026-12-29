import { describe, expect, it } from "vitest";
import { codexInitializeParams } from "./protocol/codex-helpers.js";
import type { AgentEntry } from "./types.js";
import { createModelProbe, parseModelList } from "./model-probe.js";
import type { ProbeProcess, SpawnFn } from "../probe/probe-process.js";

const ENTRY: AgentEntry = { id: "codex", kind: "codex", label: "Codex", command: "codex", args: [], files: [], preset: false };

class FakeProcess implements ProbeProcess {
  written: string[] = [];
  stdinEnded = false;
  dataListeners: ((chunk: string) => void)[] = [];
  errorListeners: ((error: Error) => void)[] = [];
  closeListeners: (() => void)[] = [];
  exitCode: number | null = null;
  signalCode: NodeJS.Signals | null = null;

  stdin = {
    write: (line: string) => {
      this.written.push(line);
    },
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

  reply(message: unknown): void {
    for (const listener of this.dataListeners) listener(`${JSON.stringify(message)}\n`);
  }
}

function setup(): { probe: ReturnType<typeof createModelProbe>; procs: FakeProcess[] } {
  const procs: FakeProcess[] = [];
  const spawn: SpawnFn = () => {
    const proc = new FakeProcess();
    procs.push(proc);
    return proc;
  };
  return { probe: createModelProbe({ spawn, timeoutMs: 50 }), procs };
}

function parse(line: string): Record<string, unknown> {
  return JSON.parse(line) as Record<string, unknown>;
}

describe("parseModelList", () => {
  it("parses data-wrapped and bare arrays, prefers id over model, drops hidden and junk", () => {
    expect(
      parseModelList({
        data: [
          { id: "gpt-5", displayName: "GPT-5" },
          { model: "o3" },
          { id: "hidden-one", hidden: true },
          { junk: true },
          "nope",
        ],
      }),
    ).toEqual([
      { id: "gpt-5", label: "GPT-5" },
      { id: "o3" },
    ]);
    expect(parseModelList([{ id: "m1" }])).toEqual([{ id: "m1" }]);
  });

  it("throws on unrecognized shapes so the static fallback applies", () => {
    for (const bad of [null, "x", { data: "bad" }, 42]) {
      expect(() => parseModelList(bad)).toThrow("model/list 响应形状无法识别");
    }
  });
});

describe("model probe", () => {
  it("runs initialize → initialized → model/list and resolves parsed models", async () => {
    const { probe, procs } = setup();
    const pending = probe.listModels(ENTRY);
    const proc = procs[0];
    if (proc === undefined) throw new Error("进程未启动");
    const init = parse(proc.written[0] ?? "");
    expect(init).toMatchObject({ jsonrpc: "2.0", id: 1, method: "initialize", params: codexInitializeParams() });
    proc.reply({ jsonrpc: "2.0", id: 1, result: {} });
    expect(parse(proc.written[1] ?? "")).toMatchObject({ jsonrpc: "2.0", method: "initialized", params: {} });
    expect(parse(proc.written[2] ?? "")).toMatchObject({ jsonrpc: "2.0", id: 2, method: "model/list" });
    proc.reply({ jsonrpc: "2.0", id: 2, result: { data: [{ id: "gpt-5" }] } });
    await expect(pending).resolves.toEqual([{ id: "gpt-5" }]);
    expect(proc.stdinEnded).toBe(true);
  });

  it("rejects on rpc errors, early exit and timeout", async () => {
    const { probe, procs } = setup();
    const failing = probe.listModels(ENTRY);
    procs[0]?.reply({ jsonrpc: "2.0", id: 1, error: { code: -32000, message: "nope" } });
    await expect(failing).rejects.toThrow("initialize 失败：nope (code=-32000)");

    const closed = probe.listModels(ENTRY);
    procs[1]?.closeListeners.forEach((listener) => listener());
    await expect(closed).rejects.toThrow("codex 进程提前退出");

    const errored = probe.listModels(ENTRY);
    procs[2]?.errorListeners.forEach((listener) => listener(new Error("ENOENT")));
    await expect(errored).rejects.toThrow("ENOENT");

    const timedOut = probe.listModels(ENTRY);
    await expect(timedOut).rejects.toThrow("model/list 探测超时");
    expect(procs[3]?.stdinEnded).toBe(true);
  });

  it("rejects when spawn throws synchronously", async () => {
    const probe = createModelProbe({
      spawn: () => {
        throw new Error("spawn failed");
      },
    });
    await expect(probe.listModels(ENTRY)).rejects.toThrow("spawn failed");
  });

  it("caches successful probes per command+args until TTL expiry", async () => {
    let clock = 1000;
    const procs: FakeProcess[] = [];
    const timed = createModelProbe({
      spawn: () => {
        const proc = new FakeProcess();
        procs.push(proc);
        return proc;
      },
      now: () => clock,
      timeoutMs: 50,
    });
    const first = timed.listModels(ENTRY);
    procs[0]?.reply({ jsonrpc: "2.0", id: 1, result: {} });
    procs[0]?.reply({ jsonrpc: "2.0", id: 2, result: [{ id: "m1" }] });
    await expect(first).resolves.toEqual([{ id: "m1" }]);
    await expect(timed.listModels(ENTRY)).resolves.toEqual([{ id: "m1" }]);
    expect(procs).toHaveLength(1);
    clock += 11 * 60 * 1000;
    const refreshed = timed.listModels(ENTRY);
    procs[1]?.reply({ jsonrpc: "2.0", id: 1, result: {} });
    procs[1]?.reply({ jsonrpc: "2.0", id: 2, result: [{ id: "m2" }] });
    await expect(refreshed).resolves.toEqual([{ id: "m2" }]);
    expect(procs).toHaveLength(2);
  });

  it("single-flights concurrent probes and does not cache failures", async () => {
    const { probe, procs } = setup();
    const first = probe.listModels(ENTRY);
    const second = probe.listModels(ENTRY);
    expect(procs).toHaveLength(1);
    procs[0]?.reply({ jsonrpc: "2.0", id: 1, result: {} });
    procs[0]?.reply({ jsonrpc: "2.0", id: 2, result: [{ id: "m1" }] });
    await expect(first).resolves.toEqual([{ id: "m1" }]);
    await expect(second).resolves.toEqual([{ id: "m1" }]);

    const failing = probe.listModels({ ...ENTRY, command: "other-codex" });
    procs[1]?.closeListeners.forEach((listener) => listener());
    await expect(failing).rejects.toThrow("codex 进程提前退出");
    const retried = probe.listModels({ ...ENTRY, command: "other-codex" });
    expect(procs).toHaveLength(3);
    procs[2]?.reply({ jsonrpc: "2.0", id: 1, result: {} });
    procs[2]?.reply({ jsonrpc: "2.0", id: 2, result: [{ id: "m2" }] });
    await expect(retried).resolves.toEqual([{ id: "m2" }]);
  });
});
