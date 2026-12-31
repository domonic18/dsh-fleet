// 事件去重：事件总线重连可能重发，按 event_id / message_id 记最近 N 条
export function createDedupe(max = 2000): { isNew(key: string): boolean } {
  const seen = new Set<string>();
  return {
    isNew(key) {
      if (seen.has(key)) return false;
      seen.add(key);
      // Set 按插入序迭代：最老的一条先淘汰
      while (seen.size > max) {
        const oldest = seen.values().next().value;
        if (oldest !== undefined) seen.delete(oldest);
      }
      return true;
    },
  };
}
