import { isAbsolute, normalize } from "node:path";

// 工作区路径规整：必须是不含 NUL 的绝对路径，折叠 `.`/`..` 并去掉尾部分隔符（根目录除外）
export function normalizeWorkspacePath(input: unknown): string | undefined {
  if (typeof input !== "string" || input.length === 0 || input.includes("\0")) return undefined;
  if (!isAbsolute(input)) return undefined;
  const normalized = normalize(input);
  if (normalized.length > 1 && normalized.endsWith("/")) return normalized.slice(0, -1);
  return normalized;
}
