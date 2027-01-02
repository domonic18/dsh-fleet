import type { Table } from "../agents/types.js";

// 读全表并校验：损坏的记录跳过，每个坏键只告警一次（读全表是热路径，不能每读一次刷一条日志）
export function createRecordReader<T>(
  table: Table<T>,
  problems: (raw: unknown) => string[],
  warn?: (message: string) => void,
  label = "",
): () => T[] {
  const warned = new Set<string>();
  const prefix = label.length > 0 ? `${label} ` : "";
  return () => {
    const valid: T[] = [];
    for (const key of table.keys()) {
      const record = table.get(key);
      if (record === undefined) continue;
      const found = problems(record);
      if (found.length === 0) {
        valid.push(record);
      } else if (!warned.has(key)) {
        warned.add(key);
        warn?.(`${prefix}记录 ${key} 损坏，已跳过：${found.join("；")}`);
      }
    }
    return valid;
  };
}
