import { resolve } from "node:path";
import type { AgentsManager } from "../agents/manager.js";
import { createBindings } from "./bindings.js";
import { createImEngine } from "./engine.js";
import type { ImEngine } from "./engine.js";
import { createOutbox } from "./outbox.js";
import { createImState } from "./state.js";
import { createLocalTurnHost } from "./turn-host.js";
import type { ImAdapter } from "./types.js";

export interface ImServiceOptions {
  agents: { manager: AgentsManager; dataDir: string };
  // 状态目录，缺省与 devices 同级：~/.dsh-fleet/data/im
  dir?: string;
  adapters?: readonly ImAdapter[];
  now?(): number;
  warn?(message: string): void;
}

export interface ImService extends ImEngine {
  start(): Promise<void>;
  dispose(): Promise<void>;
}

// 组合根：存储 + 发件箱 + 引擎。接入新 IM = 新增一个适配器目录，在这里多传一个适配器
export function createImService(options: ImServiceOptions): ImService {
  const now = options.now ?? ((): number => Date.now());
  const warn = options.warn ?? ((): void => {});
  const adapters = options.adapters ?? [];
  const state = createImState({ dir: options.dir ?? resolve(options.agents.dataDir, "../im"), warn });
  const outbox = createOutbox({
    table: state.outbox,
    now,
    warn,
    send: async (channel, chatId, text) => {
      const adapter = adapters.find((candidate) => candidate.id === channel);
      if (adapter === undefined) throw new Error(`通道 ${channel} 未注册`);
      await adapter.postAnswer(chatId, text);
    },
  });
  const engine = createImEngine({
    host: createLocalTurnHost(options.agents.manager),
    bindings: createBindings({ table: state.bindings, now, warn }),
    outbox,
    adapters,
    now,
    warn,
  });
  return {
    ...engine,
    async start() {
      outbox.start();
      await engine.start();
    },
    async dispose() {
      await engine.dispose();
      outbox.dispose();
    },
  };
}
