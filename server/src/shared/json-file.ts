import { mkdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { mkdir, rename, rm, writeFile } from "node:fs/promises";
import { dirname } from "node:path";

export interface JsonWriteOptions {
  mode?: number;
  pretty?: boolean;
}

let seq = 0;

function tmpName(file: string): string {
  seq = (seq + 1) % 1_000_000;
  return `${file}.${String(process.pid)}.${String(seq)}.tmp`;
}

function serialize(value: unknown, pretty?: boolean): string {
  return `${JSON.stringify(value, null, pretty ? 2 : undefined)}\n`;
}

// 同目录临时文件 + rename 原子替换，进程中途崩溃不会留下半截 JSON；失败时清掉临时文件
export function writeJsonFileAtomicSync(file: string, value: unknown, options: JsonWriteOptions = {}): void {
  mkdirSync(dirname(file), { recursive: true, ...(options.mode !== undefined ? { mode: 0o700 } : {}) });
  const tmp = tmpName(file);
  try {
    writeFileSync(tmp, serialize(value, options.pretty), { encoding: "utf8", ...(options.mode !== undefined ? { mode: options.mode } : {}) });
    renameSync(tmp, file);
  } catch (error) {
    rmSync(tmp, { force: true });
    throw error;
  }
}

export async function writeJsonFileAtomic(file: string, value: unknown, options: JsonWriteOptions = {}): Promise<void> {
  await mkdir(dirname(file), { recursive: true, ...(options.mode !== undefined ? { mode: 0o700 } : {}) });
  const tmp = tmpName(file);
  try {
    await writeFile(tmp, serialize(value, options.pretty), { encoding: "utf8", ...(options.mode !== undefined ? { mode: options.mode } : {}) });
    await rename(tmp, file);
  } catch (error) {
    await rm(tmp, { force: true });
    throw error;
  }
}
