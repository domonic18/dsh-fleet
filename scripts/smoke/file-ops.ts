// fleet-smoke 第 ⑳ 段：机器人目录内的文件读写全链路（拆出来控制主脚本体积）
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

type Post = (path: string, body: unknown) => Promise<{ status: number; text: string }>;

export async function fileOpsSmoke(
  post: Post,
  json: (text: string) => Record<string, unknown>,
  assert: (condition: unknown, message: string) => asserts condition,
  root: string,
  outside: string,
): Promise<void> {
  const notes = join(root, "docs", "notes.md");
  assert(json((await post("/api/agents/fs/create", { path: join(root, "docs"), kind: "dir" })).text).ok === true, "⑳a fs/create 新建文件夹");
  assert(json((await post("/api/agents/fs/create", { path: notes, kind: "file" })).text).path === notes, "⑳b fs/create 新建文件");
  writeFileSync(notes, "# 冒烟\n");
  const view = json((await post("/api/agents/fs/read", { path: notes })).text).file as { kind: string; content: string };
  assert(view.kind === "text" && view.content === "# 冒烟\n", "⑳c fs/read 读到文本内容");
  assert((await post("/api/agents/fs/create", { path: notes, kind: "file" })).status === 409, "⑳d 重名 409");
  const renamed = join(root, "docs", "renamed.md");
  assert(json((await post("/api/agents/fs/rename", { path: notes, name: "renamed.md" })).text).path === renamed, "⑳e fs/rename 重命名");
  const ticket = json((await post("/api/agents/fs/delete", { path: renamed })).text);
  assert(ticket.ok === true && !existsSync(renamed), "⑳f fs/delete 移出工作区");
  assert(json((await post("/api/agents/fs/restore", { token: ticket.token })).text).path === renamed, "⑳g fs/restore 撤销删除");
  assert(readFileSync(renamed, "utf8") === "# 冒烟\n", "⑳h 撤销后内容完好");
  assert((await post("/api/agents/fs/read", { path: outside })).status === 403, "⑳j 机器人目录之外 403");
  assert((await post("/api/agents/fs/delete", { path: root })).status === 400, "⑳k 不能删除机器人目录本身");
}
