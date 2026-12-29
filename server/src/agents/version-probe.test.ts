import { describe, expect, it } from "vitest";
import type { ProbeProcess, SpawnFn } from "../probe/probe-process.js";
import type { AgentEntry } from "./types.js";
import { createVersionProbe } from "./version-probe.js";

const CLAUDE: AgentEntry = { id: "claude-code", kind: "claude-code", label: "Claude Code", command: "claude", args: [], files: [], preset: false };
const ACP: AgentEntry = { id: "my-acp", kind: "acp", label: "My ACP", command: "my-acp", args: [], files: [], preset: false };

function fakeSpawnRecording(spawns: string[]): SpawnFn {
  return (command) => {
    spawns.push(command);
    const closeListeners: (() => void)[] = [];
    const proc: ProbeProcess = {
      stdin: null,
      stdout: null,
      on: (event, listener) => {
        if (event === "close") closeListeners.push(listener as () => void);
      },
      kill: () => undefined,
      exitCode: 0,
      signalCode: null,
    };
    queueMicrotask(() => {
      for (const listener of closeListeners) listener();
    });
    return proc;
  };
}

describe("agent version probe", () => {
  it("skips kinds without a reliable --version probe", async () => {
    const spawns: string[] = [];
    const probe = createVersionProbe({ spawn: fakeSpawnRecording(spawns) });
    await expect(probe.version(ACP)).rejects.toThrow("该 Agent 类型不探测版本");
    expect(spawns).toHaveLength(0);
  });

  it("delegates supported kinds to the shared command probe keyed by entry command", async () => {
    const spawns: string[] = [];
    const probe = createVersionProbe({ spawn: fakeSpawnRecording(spawns), timeoutMs: 50 });
    // 退出 0 但无版本 token：走到共享探测的解析分支即说明已按 command 委托
    await expect(probe.version(CLAUDE)).rejects.toThrow("--version 输出无法识别");
    expect(spawns).toEqual(["claude"]);
  });
});
