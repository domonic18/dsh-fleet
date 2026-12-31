import { homedir } from "node:os";
import { isAbsolute, join, normalize } from "node:path";

export function homeDirectory(): string {
  return homedir();
}

// 路径授权分两层，只读与改动走不同门槛（服务只绑回环、POST 只收 JSON 且不发 CORS，威胁面是本机误操作）：
// - 只读（目录树 fs/tree、git 状态、目录选择 fs/list）：任意绝对路径。会话可以在未登记为机器人的目录里跑
//   （DSH 引擎默认目录），列目录名与 git 状态不改任何东西
// - 读写增删改（workspace-files）：必须落在已登记机器人目录内、两侧 realpath，见 createWorkspaceFiles
//
// 工作区路径规整：`~` 先展开到 home，之后必须是不含 NUL 的绝对路径，折叠 `.`/`..` 并去掉尾部分隔符（根目录除外）
export function normalizeWorkspacePath(input: unknown): string | undefined {
  if (typeof input !== "string" || input.length === 0 || input.includes("\0")) return undefined;
  // `~` / `~/x` 展开到服务进程用户的 home（runner 模式下即远端用户 home），`~other` 不支持
  const expanded = input === "~" ? homedir() : input.startsWith("~/") ? join(homedir(), input.slice(2)) : input;
  if (!isAbsolute(expanded)) return undefined;
  const normalized = normalize(expanded);
  if (normalized.length > 1 && normalized.endsWith("/")) return normalized.slice(0, -1);
  return normalized;
}
