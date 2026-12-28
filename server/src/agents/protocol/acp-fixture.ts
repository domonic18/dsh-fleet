import type { DeltaField, MetaPatch, Protocol, ProtocolStartOptions } from "../types.js";
import { createAcpProtocol } from "./acp.js";

export interface Written {
  jsonrpc?: string;
  id?: number;
  method?: string;
  params?: unknown;
  result?: unknown;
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
  update(update: unknown): void;
  handshake(): void;
  ready(opts?: Partial<ProtocolStartOptions>): TestCtx;
  types(type: string): TestEvent[];
  lastWritten(): Written | undefined;
}

export function setup(opts: Partial<ProtocolStartOptions> = {}): TestCtx {
  const written: Written[] = [];
  const events: TestEvent[] = [];
  const deltas: { itemId: string; field: DeltaField; delta: string }[] = [];
  const metas: MetaPatch[] = [];
  const protocol = createAcpProtocol({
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
    update: (update) => ctx.line({ jsonrpc: "2.0", method: "session/update", params: { sessionId: "sess-1", update } }),
    types: (type) => events.filter((event) => event.type === type),
    lastWritten: () => written[written.length - 1],
    handshake: () => {
      ctx.line({ jsonrpc: "2.0", id: 1, result: {} });
      ctx.line({ jsonrpc: "2.0", id: 2, result: { sessionId: "sess-1" } });
    },
    ready: (opts2) => {
      const other = setup(opts2);
      other.handshake();
      return other;
    },
  };
  return ctx;
}
