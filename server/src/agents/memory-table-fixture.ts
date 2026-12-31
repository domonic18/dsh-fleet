import type { Table } from "./types.js";

// 测试用内存表：与 fs 表同语义（keys 按字典序、list 按前缀过滤后可取到值）
export interface MemoryTable<T> extends Table<T> {
  map: Map<string, T>;
  deleted: string[];
}

export function memoryTable<T>(): MemoryTable<T> {
  const map = new Map<string, T>();
  const deleted: string[] = [];
  const keysWith = (prefix: string): string[] =>
    [...map.keys()]
      .filter((key) => key.startsWith(prefix))
      .sort();
  return {
    map,
    deleted,
    keys: (prefix = "") => keysWith(prefix),
    list: (prefix) => {
      const values: T[] = [];
      for (const key of keysWith(prefix)) {
        const value = map.get(key);
        if (value !== undefined) values.push(value);
      }
      return values;
    },
    get: (key) => map.get(key),
    put: async (key, value) => {
      map.set(key, value);
    },
    delete: async (key) => {
      map.delete(key);
    },
    deleteMany: async (keys) => {
      deleted.push(...keys);
      for (const key of keys) map.delete(key);
    },
  };
}
