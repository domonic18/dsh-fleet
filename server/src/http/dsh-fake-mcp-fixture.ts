// 假 DSH 的 mcp-manager / settings / skills 段：镜像宿主 settings/mutate 校验与 mcpManager 流帧
import type { Duplex } from "node:stream";
import type {
  McpManagedServerStatus,
  McpManagedServerView,
  McpProbeResult,
  SettingsNamespaceView,
  SkillEntry,
} from "../dsh-client/types.js";

export interface FakeMcpStream {
  streamId: string;
  socket: Duplex;
}

type Envelope = (value: unknown) => void;
type Fail = (code: string, message: string, details?: unknown) => void;
type SendFrame = (socket: Duplex, frame: unknown) => void;

export interface FakeMcp {
  revision: number;
  probeResult: McpProbeResult;
  streams: FakeMcpStream[];
  skills: SkillEntry[];
  handle(method: string, args: Record<string, unknown>, envelope: Envelope, fail: Fail): boolean;
  openWatch(streamId: string, socket: Duplex): void;
  setStatus(name: string, status: McpManagedServerStatus): void;
}

const DEFAULT_SKILLS: SkillEntry[] = [
  { name: "demo-skill", description: "演示技能", whenToUse: "演示时用", path: "/skills/demo/SKILL.md", modelInvocable: true },
  { name: "manual-only", description: "只能手动调用的技能", modelInvocable: false },
];

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

export function createFakeMcp(sendFrame: SendFrame): FakeMcp {
  const userServers = new Map<string, Record<string, unknown>>();
  const statusOverrides = new Map<string, McpManagedServerStatus>();
  const streams: FakeMcpStream[] = [];
  const fake: FakeMcp = {
    revision: 0,
    probeResult: {
      ok: true,
      serverInfo: { name: "fake-mcp", version: "1.0.0" },
      toolNames: ["echo", "ping"],
      truncated: false,
      durationMs: 12,
      closeConfirmed: true,
    },
    streams,
    skills: [...DEFAULT_SKILLS],
    handle,
    openWatch,
    setStatus,
  };

  function resolvedEntry(name: string): Record<string, unknown> | undefined {
    const raw = userServers.get(name);
    if (raw === undefined) return undefined;
    return {
      transport: "stdio",
      command: "",
      args: [],
      env: {},
      cwd: "",
      url: "",
      headers: {},
      startupTimeoutMs: 30_000,
      ...raw,
      enabled: raw.enabled !== false,
      toolLoading: raw.toolLoading === "on-demand" ? "on-demand" : "eager",
    };
  }

  function serverView(name: string): McpManagedServerView {
    const override = statusOverrides.get(name);
    const entry = resolvedEntry(name);
    const status: McpManagedServerStatus =
      override ?? (entry?.enabled === false ? { state: "disabled" } : { state: "connected", toolCount: 2, connectedAt: 1 });
    return { name, configured: true, status };
  }

  function views(): McpManagedServerView[] {
    return [...userServers.keys()].map(serverView);
  }

  function namespaceView(): SettingsNamespaceView {
    const resolved: Record<string, unknown> = {};
    for (const name of userServers.keys()) resolved[name] = resolvedEntry(name);
    return {
      ns: "mcp-manager",
      applies: "live",
      revision: fake.revision,
      autoGenerate: true,
      value: { servers: resolved },
      base: { servers: {} },
      user: { servers: Object.fromEntries(userServers) },
      secrets: [],
    };
  }

  function pushFrame(): void {
    const frame = views();
    for (const stream of streams) {
      sendFrame(stream.socket, { type: "item", streamId: stream.streamId, value: frame });
    }
  }

  function setStatus(name: string, status: McpManagedServerStatus): void {
    statusOverrides.set(name, status);
    pushFrame();
  }

  function openWatch(streamId: string, socket: Duplex): void {
    streams.push({ streamId, socket });
    sendFrame(socket, { type: "item", streamId, value: views() });
  }

  function applyOp(op: Record<string, unknown>, fail: Fail): boolean {
    const path = Array.isArray(op.path) ? (op.path as unknown[]) : [];
    if (path[0] !== "servers" || typeof path[1] !== "string") {
      fail("settings/rejected", `settings/rejected: unsupported path ${JSON.stringify(path)}`);
      return false;
    }
    const name = path[1];
    if (!/^[A-Za-z0-9_-]{1,32}$/.test(name)) {
      fail("settings/rejected", `settings/rejected: servers.${name}: server name must match /^[A-Za-z0-9_-]{1,32}$/`);
      return false;
    }
    if (op.op === "unset" && path.length === 2) {
      userServers.delete(name);
      statusOverrides.delete(name);
      return true;
    }
    if (op.op === "set" && path.length === 2) {
      const entry = op.value;
      if (!isRecord(entry) || (entry.transport !== "stdio" && entry.transport !== "streamable-http")) {
        fail("settings/rejected", `settings/rejected: $.servers.${name}.transport expected "stdio" | "streamable-http"`);
        return false;
      }
      if (entry.transport === "stdio" && (typeof entry.command !== "string" || entry.command.length === 0)) {
        fail("settings/rejected", `settings/rejected: servers.${name}: a stdio server requires "command"`);
        return false;
      }
      if (entry.transport === "streamable-http" && (typeof entry.url !== "string" || entry.url.length === 0)) {
        fail("settings/rejected", `settings/rejected: servers.${name}: an HTTP server requires "url"`);
        return false;
      }
      userServers.set(name, { ...entry });
      statusOverrides.delete(name);
      return true;
    }
    if (op.op === "set" && path.length === 3 && path[2] === "enabled") {
      const current = userServers.get(name);
      if (current === undefined) {
        fail("settings/rejected", `settings/rejected: servers.${name}: unknown server`);
        return false;
      }
      userServers.set(name, { ...current, enabled: op.value });
      statusOverrides.delete(name);
      return true;
    }
    fail("settings/rejected", `settings/rejected: unsupported path ${JSON.stringify(path)}`);
    return false;
  }

  function handle(method: string, args: Record<string, unknown>, envelope: Envelope, fail: Fail): boolean {
    if (method === "skills/list") {
      const sessionId = isRecord(args.request) ? args.request.sessionId : undefined;
      if (typeof sessionId !== "string" || sessionId.length === 0) {
        fail("gateway/bad-request", "skills/list requires request.sessionId");
        return true;
      }
      if (sessionId === "missing") {
        fail("session/not-found", `session "${sessionId}" not found`, { sessionId });
        return true;
      }
      envelope({ skills: fake.skills });
      return true;
    }
    if (method === "settings/describe") {
      envelope({ writable: true, hasDocument: true, namespaces: [namespaceView()] });
      return true;
    }
    if (method === "settings/mutate") {
      if (args.ns !== "mcp-manager") {
        fail("gateway/bad-request", `settings/mutate: unknown namespace "${String(args.ns)}"`);
        return true;
      }
      const expected = args.expectedRevision;
      if (typeof expected === "number" && expected !== fake.revision) {
        fail("settings/conflict", `settings namespace "mcp-manager" changed since it was read (expected revision ${expected}, now ${fake.revision})`, {
          ns: args.ns,
          expected,
          actual: fake.revision,
        });
        return true;
      }
      const ops = Array.isArray(args.ops) ? args.ops : [];
      for (const op of ops) {
        if (!isRecord(op) || !applyOp(op, fail)) return true;
      }
      fake.revision += 1;
      envelope(namespaceView());
      pushFrame();
      return true;
    }
    if (method === "mcpManager/probe") {
      const name = args.name;
      if (typeof name !== "string" || resolvedEntry(name) === undefined) {
        fail("gateway/internal", `mcp-manager: unknown server "${String(name)}"`);
        return true;
      }
      envelope(fake.probeResult);
      return true;
    }
    if (method === "mcpManager/restart") {
      const name = args.name;
      if (typeof name !== "string" || resolvedEntry(name) === undefined) {
        fail("gateway/internal", `mcp-manager: unknown server "${String(name)}" — it is neither configured nor registered`);
        return true;
      }
      envelope(undefined);
      setStatus(name, { state: "connecting", attempt: 0 });
      return true;
    }
    return false;
  }

  return fake;
}
