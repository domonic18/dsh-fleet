import type { DeltaField, MetaPatch, Protocol, ProtocolStartOptions } from "../types.js";
import { createCodexProtocol } from "./codex-app-server.js";

export const APPROVAL_OPTIONS = [
  { id: "accept", label: "允许", kind: "allow_once" },
  { id: "acceptForSession", label: "本会话内允许", kind: "allow_always" },
  { id: "decline", label: "拒绝", kind: "deny" },
  { id: "cancel", label: "取消", kind: "deny" },
];

export interface Written {
  jsonrpc?: string;
  id?: number;
  method?: string;
  params?: unknown;
  [key: string]: unknown;
}

export interface TestEvent {
  type: string;
  itemId?: string;
  [key: string]: unknown;
}

export interface TestCtx {
  protocol: Protocol;
  written: Written[];
  events: TestEvent[];
  deltas: { itemId: string; field: DeltaField; delta: string }[];
  metas: MetaPatch[];
  line(message: unknown): void;
  handshake(threadResult?: unknown): void;
  ready(opts?: Partial<ProtocolStartOptions>): TestCtx;
  types(type: string): TestEvent[];
  lastWritten(): Written | undefined;
}

export function setup(opts: Partial<ProtocolStartOptions> = {}): TestCtx {
  const written: Written[] = [];
  const events: TestEvent[] = [];
  const deltas: { itemId: string; field: DeltaField; delta: string }[] = [];
  const metas: MetaPatch[] = [];
  const protocol = createCodexProtocol({
    write: (line) => written.push(JSON.parse(line) as Written),
    emit: (event) => events.push(event as unknown as TestEvent),
    delta: (itemId, field, delta) => deltas.push({ itemId, field, delta }),
    meta: (patch) => metas.push(patch),
  });
  protocol.start({ cwd: "", ...opts });
  const ctx: TestCtx = {
    protocol,
    written,
    events,
    deltas,
    metas,
    line: (message) => protocol.handleLine(JSON.stringify(message)),
    handshake: (threadResult: unknown = { threadId: "th_1" }) => {
      ctx.line({ jsonrpc: "2.0", id: 1, result: {} });
      ctx.line({ jsonrpc: "2.0", id: 2, result: threadResult });
    },
    ready: (opts2) => {
      const ctx2 = setup(opts2);
      ctx2.handshake();
      return ctx2;
    },
    types: (type) => events.filter((event) => event.type === type),
    lastWritten: () => written[written.length - 1],
  };
  return ctx;
}
