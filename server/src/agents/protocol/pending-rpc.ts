export interface PendingRpcEntry {
  kind: string;
  params?: unknown;
}

// JSON-RPC 请求 id 与待回包登记的公共骨架：allocId 与 send 共用同一自增序列（错误条目编号也走 allocId 防撞号）；
// take 一次完成读取并删除，避免响应重复处理
export function createPendingRpc(): {
  allocId(): number;
  send(kind: string, params?: unknown): number;
  take(id: unknown): PendingRpcEntry | undefined;
  reset(): void;
} {
  let nextId = 1;
  const entries = new Map<number, PendingRpcEntry>();
  return {
    allocId: () => nextId++,
    send(kind, params) {
      const id = nextId++;
      entries.set(id, params === undefined ? { kind } : { kind, params });
      return id;
    },
    take(id) {
      const key = id as number;
      const entry = entries.get(key);
      entries.delete(key);
      return entry;
    },
    reset() {
      nextId = 1;
      entries.clear();
    },
  };
}
