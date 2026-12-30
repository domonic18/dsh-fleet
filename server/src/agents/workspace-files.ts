import { randomUUID } from "node:crypto";
import { cpSync, closeSync, lstatSync, mkdirSync, openSync, readdirSync, readFileSync, readSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import type { Stats } from "node:fs";
import { basename, dirname, join } from "node:path";
import { sniffImage } from "./attachments.js";
import { normalizeWorkspacePath } from "./store-records.js";

// 只读文件头：够判定二进制并截出预览上限，再大的文件也不整读
const HEAD_MAX_BYTES = 1_048_576;
const PREVIEW_MAX_CHARS = 200_000;
const IMAGE_MAX_BYTES = 20 * 1024 * 1024;
const NAME_MAX_BYTES = 255;
const TRASH_TTL_MS = 30 * 24 * 60 * 60 * 1000;
const TOKEN = /^[0-9]{13}-[0-9a-f-]{36}$/;
const SVG_HEAD_BYTES = 1024;

// status 映射到 HTTP 状态码；本模块不依赖 http 层，由路由转换
export class WorkspaceFileError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

export type FileView =
  | { kind: "text"; path: string; name: string; size: number; mtime: number; content: string; truncated: boolean }
  | { kind: "image"; path: string; name: string; size: number; mtime: number }
  | { kind: "unsupported"; path: string; name: string; size: number; mtime: number; reason: "binary" | "not-utf8" };

export interface TrashTicket {
  token: string;
  path: string;
}

export interface WorkspaceImage {
  bytes: Buffer;
  mimeType: string;
}

export interface WorkspaceFiles {
  read(path: string): FileView;
  image(path: string): WorkspaceImage;
  create(path: string, kind: "file" | "dir"): string;
  rename(path: string, name: string): string;
  remove(path: string): TrashTicket;
  restore(token: string): string;
  purgeTrash(now?: number): void;
}

function isWithin(path: string, dir: string): boolean {
  return path === dir || path.startsWith(dir.endsWith("/") ? dir : `${dir}/`);
}

// lstat：断链也算已占用，否则 rename 会悄悄盖掉它
function entryExists(path: string): boolean {
  try {
    lstatSync(path);
    return true;
  } catch {
    return false;
  }
}

function validateName(name: string): void {
  if (name.trim().length === 0) throw new WorkspaceFileError(400, "名称不能为空");
  if (name === "." || name === "..") throw new WorkspaceFileError(400, "名称不合法");
  if (name !== name.trim()) throw new WorkspaceFileError(400, "名称首尾不能有空格");
  if ([...name].some((char) => char === "/" || char === "\\" || char.charCodeAt(0) < 0x20 || char.charCodeAt(0) === 0x7f)) {
    throw new WorkspaceFileError(400, "名称不能包含 / 或控制字符");
  }
  if (Buffer.byteLength(name, "utf8") > NAME_MAX_BYTES) throw new WorkspaceFileError(400, `名称过长（最多 ${NAME_MAX_BYTES} 字节）`);
}

function readHead(path: string, limit: number): Buffer {
  const handle = openSync(path, "r");
  try {
    const buffer = Buffer.alloc(limit);
    return buffer.subarray(0, readSync(handle, buffer, 0, limit, 0));
  } finally {
    closeSync(handle);
  }
}

// 截断处可能切在多字节字符中间：最多丢掉结尾 3 字节重试，仍失败即不是 UTF-8 文本
function decodeHead(bytes: Buffer): string | undefined {
  const decoder = new TextDecoder("utf-8", { fatal: true });
  for (let drop = 0; drop <= 3; drop += 1) {
    try {
      return decoder.decode(drop === 0 ? bytes : bytes.subarray(0, bytes.length - drop));
    } catch {
      /* 继续丢结尾字节 */
    }
  }
  return undefined;
}

function isSvg(path: string, head: Buffer): boolean {
  return path.toLowerCase().endsWith(".svg") && head.subarray(0, SVG_HEAD_BYTES).toString("latin1").includes("<svg");
}

// 机器人目录内的文件读写与增删改；删除 = 移进 <dataDir>/trash，30 天内可撤销
export function createWorkspaceFiles(deps: { dataDir: string; roots(): string[] }): WorkspaceFiles {
  const trashDir = join(deps.dataDir, "trash");

  // 目标必须落在某个已登记机器人目录内，两侧都走 realpath：符号链接不能把操作引到目录之外。
  // read 跟随末级链接（读的是链接指向的内容）；entry 只校验父目录（新建时目标还不存在，删除 / 重命名动的是目录项本身）
  function locate(input: string, mode: "read" | "entry"): { path: string; root: string; isRoot: boolean } {
    const path = normalizeWorkspacePath(input);
    if (path === undefined) throw new WorkspaceFileError(400, "路径须为绝对路径");
    const root = deps.roots().find((candidate) => candidate === path);
    if (root !== undefined) return { path, root, isRoot: true };
    let real: string;
    try {
      real = realpathSync(mode === "read" ? path : dirname(path));
    } catch {
      throw new WorkspaceFileError(404, "文件不存在");
    }
    for (const root of deps.roots()) {
      let realRoot: string;
      try {
        realRoot = realpathSync(root);
      } catch {
        continue;
      }
      if (isWithin(real, realRoot)) return { path, root, isRoot: false };
    }
    throw new WorkspaceFileError(403, "只能访问机器人目录内的文件");
  }

  function fileStat(path: string): Stats {
    let stat: Stats;
    try {
      stat = statSync(path);
    } catch {
      throw new WorkspaceFileError(404, "文件不存在");
    }
    if (!stat.isFile()) throw new WorkspaceFileError(400, "路径不是文件");
    return stat;
  }

  function read(input: string): FileView {
    const { path } = locate(input, "read");
    const stat = fileStat(path);
    const base = { path, name: basename(path), size: stat.size, mtime: Math.floor(stat.mtimeMs) };
    const head = readHead(path, HEAD_MAX_BYTES);
    if (stat.size <= IMAGE_MAX_BYTES && (sniffImage(head) !== undefined || isSvg(path, head))) return { kind: "image", ...base };
    if (head.includes(0)) return { kind: "unsupported", ...base, reason: "binary" };
    const decoded = decodeHead(head);
    if (decoded === undefined) return { kind: "unsupported", ...base, reason: "not-utf8" };
    let content = decoded;
    let truncated = head.length < stat.size;
    if (content.length > PREVIEW_MAX_CHARS) {
      // 截在行边界，不留半行
      const lineEnd = content.lastIndexOf("\n", PREVIEW_MAX_CHARS);
      content = lineEnd > PREVIEW_MAX_CHARS / 2 ? content.slice(0, lineEnd + 1) : content.slice(0, PREVIEW_MAX_CHARS);
      truncated = true;
    }
    return { kind: "text", ...base, content, truncated };
  }

  function image(input: string): WorkspaceImage {
    const { path } = locate(input, "read");
    const stat = fileStat(path);
    if (stat.size > IMAGE_MAX_BYTES) throw new WorkspaceFileError(413, "图片超过 20 MB，无法预览");
    const bytes = readFileSync(path);
    const mimeType = sniffImage(bytes) ?? (isSvg(path, bytes) ? "image/svg+xml" : undefined);
    if (mimeType === undefined) throw new WorkspaceFileError(415, "不是可预览的图片");
    return { bytes, mimeType };
  }

  function create(input: string, kind: "file" | "dir"): string {
    const { path, isRoot } = locate(input, "entry");
    if (isRoot) throw new WorkspaceFileError(400, "路径已是机器人目录本身");
    validateName(basename(path));
    if (entryExists(path)) throw new WorkspaceFileError(409, "已存在同名文件或文件夹");
    try {
      if (kind === "dir") mkdirSync(path);
      else writeFileSync(path, "", { flag: "wx" });
    } catch {
      throw new WorkspaceFileError(500, `无法创建 ${basename(path)}`);
    }
    return path;
  }

  function rename(input: string, name: string): string {
    if (typeof name !== "string") throw new WorkspaceFileError(400, "缺少参数：name");
    const { path, isRoot } = locate(input, "entry");
    if (isRoot) throw new WorkspaceFileError(400, "不能重命名机器人目录本身");
    validateName(name);
    if (!entryExists(path)) throw new WorkspaceFileError(404, "文件不存在");
    const target = join(dirname(path), name);
    if (target === path) return path;
    if (entryExists(target)) throw new WorkspaceFileError(409, "已存在同名文件或文件夹");
    try {
      renameSync(path, target);
    } catch {
      throw new WorkspaceFileError(500, `无法重命名 ${basename(path)}`);
    }
    return target;
  }

  const metaPath = (token: string): string => join(trashDir, `${token}.json`);

  function readMeta(token: string): { path: string; deletedAt: number } | undefined {
    try {
      const meta = JSON.parse(readFileSync(metaPath(token), "utf8")) as { path?: unknown; deletedAt?: unknown };
      return typeof meta.path === "string" && typeof meta.deletedAt === "number" ? { path: meta.path, deletedAt: meta.deletedAt } : undefined;
    } catch {
      return undefined;
    }
  }

  // 跨卷时 rename 报 EXDEV（回收站与工作区不在同一文件系统），退回复制 + 删除
  function move(from: string, to: string, label: string): void {
    try {
      try {
        renameSync(from, to);
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code !== "EXDEV") throw error;
        cpSync(from, to, { recursive: true, dereference: false });
        rmSync(from, { recursive: true });
      }
    } catch {
      throw new WorkspaceFileError(500, `无法${label} ${basename(from)}`);
    }
  }

  function remove(input: string): TrashTicket {
    const { path, isRoot } = locate(input, "entry");
    if (isRoot) throw new WorkspaceFileError(400, "不能删除机器人目录本身");
    if (!entryExists(path)) throw new WorkspaceFileError(404, "文件不存在");
    const deletedAt = Date.now();
    const token = `${deletedAt}-${randomUUID()}`;
    mkdirSync(trashDir, { recursive: true });
    move(path, join(trashDir, token), "删除");
    writeFileSync(metaPath(token), JSON.stringify({ path, deletedAt }));
    purgeTrash(deletedAt);
    return { token, path };
  }

  function restore(token: string): string {
    if (!TOKEN.test(token)) throw new WorkspaceFileError(400, "撤销凭证不合法");
    const meta = readMeta(token);
    if (meta === undefined) throw new WorkspaceFileError(404, "撤销凭证已失效");
    const trashed = join(trashDir, token);
    if (!entryExists(trashed)) {
      rmSync(metaPath(token), { force: true });
      throw new WorkspaceFileError(404, "撤销凭证已失效");
    }
    let path: string;
    try {
      path = locate(meta.path, "entry").path;
    } catch (error) {
      if (!(error instanceof WorkspaceFileError) || error.status !== 404) throw error;
      throw new WorkspaceFileError(409, "原目录已不存在，无法恢复");
    }
    if (entryExists(path)) throw new WorkspaceFileError(409, "原位置已有同名文件，无法恢复");
    move(trashed, path, "恢复");
    rmSync(metaPath(token), { force: true });
    return path;
  }

  function purgeTrash(now: number = Date.now()): void {
    let names: string[];
    try {
      names = readdirSync(trashDir);
    } catch {
      return;
    }
    for (const name of names) {
      if (name.endsWith(".json")) continue;
      const deletedAt = readMeta(name)?.deletedAt ?? Number(name.split("-")[0]);
      if (Number.isFinite(deletedAt) && now - deletedAt < TRASH_TTL_MS) continue;
      try {
        rmSync(join(trashDir, name), { recursive: true, force: true });
        rmSync(metaPath(name), { force: true });
      } catch {
        /* 清不掉的下次再试 */
      }
    }
  }

  return { read, image, create, rename, remove, restore, purgeTrash };
}
