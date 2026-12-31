import { randomUUID } from "node:crypto";
import { mkdirSync, promises as fs } from "node:fs";
import { basename, join } from "node:path";
import { StatusError } from "../shared/errors.js";
import { isSafeId } from "./ids.js";
import type { UserMessageOrigin, UserMessageOriginDetail } from "./types/transcript.js";
export const ATTACHMENT_LIMITS = {
  imageBytes: 5 * 1024 * 1024,
  fileBytes: 20 * 1024 * 1024,
  perMessage: 10,
  uploadBodyBytes: 28 * 1024 * 1024,
} as const;

const MAX_NAME = 120;
const HEADER_BYTES = 12;

// 落进 user-message 事件的附件元数据：不带 path/data，避免 SSE 与转录膨胀
export interface AttachmentMeta {
  id: string;
  name: string;
  kind: "image" | "file";
  mimeType: string;
  size: number;
}

// 喂给驱动的已暂存附件：图片带 base64 data，文件只给暂存路径
export interface PromptAttachment extends AttachmentMeta {
  path: string;
  data?: string;
}

export interface PromptInput {
  text: string;
  attachments?: PromptAttachment[];
}

// 路由入口：只收附件 id，内容由服务端从暂存读取；origin 由入口决定（HTTP 恒为 web，IM 通道传 im）
export interface PromptRequest {
  text: string;
  attachmentIds?: string[];
  origin?: UserMessageOrigin;
  originDetail?: UserMessageOriginDetail;
}

export class AttachmentError extends StatusError {}

function ascii(bytes: Buffer, from: number, to: number): string {
  return bytes.subarray(from, to).toString("latin1");
}

// 以魔数为准，不信任客户端声明的 MIME（dsh-Go 同样校验字节与类型一致）
export function sniffImage(bytes: Buffer): string | undefined {
  if (bytes.length >= 8 && bytes[0] === 0x89 && ascii(bytes, 1, 4) === "PNG") return "image/png";
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return "image/jpeg";
  if (bytes.length >= 6 && (ascii(bytes, 0, 6) === "GIF87a" || ascii(bytes, 0, 6) === "GIF89a")) return "image/gif";
  if (bytes.length >= 12 && ascii(bytes, 0, 4) === "RIFF" && ascii(bytes, 8, 12) === "WEBP") return "image/webp";
  return undefined;
}

// 只取文件名部分，去掉分隔符与控制字符；空、. 、.. 回落 file
export function safeAttachmentName(raw: unknown): string {
  const base = typeof raw === "string" ? basename(raw.replace(/\\/g, "/")) : "";
  const isPrintable = (char: string): boolean => char.charCodeAt(0) > 0x1f && char.charCodeAt(0) !== 0x7f;
  const cleaned = Array.from(base).filter(isPrintable).slice(0, MAX_NAME).join("").trim();
  return cleaned.length === 0 || cleaned === "." || cleaned === ".." ? "file" : cleaned;
}

function decodeBase64(data: unknown): Buffer {
  if (typeof data !== "string" || data.length === 0) throw new AttachmentError(400, "附件内容须为 base64 字符串");
  const bytes = Buffer.from(data, "base64");
  if (bytes.toString("base64") !== data) throw new AttachmentError(400, "附件内容不是合法 base64");
  return bytes;
}

async function readHeader(path: string): Promise<Buffer | undefined> {
  try {
    const handle = await fs.open(path, "r");
    try {
      const header = Buffer.alloc(HEADER_BYTES);
      const { bytesRead } = await handle.read(header, 0, HEADER_BYTES, 0);
      return header.subarray(0, bytesRead);
    } finally {
      await handle.close();
    }
  } catch {
    return undefined;
  }
}

export interface AttachmentStore {
  save(conversationId: string, input: { name?: unknown; mimeType?: unknown; data?: unknown }): Promise<AttachmentMeta>;
  resolve(conversationId: string, id: string): Promise<PromptAttachment | undefined>;
  read(attachment: PromptAttachment): Promise<Buffer>;
  remove(conversationId: string, id: string): Promise<boolean>;
  clear(conversationId: string): Promise<void>;
  // 该对话的暂存目录，不存在就建出来；会话 id 不合法时 undefined
  ensureStagingDir(conversationId: string): string | undefined;
}

// 暂存 <dataDir>/attachments/<conversationId>/<uuid>-<安全文件名>；按 id 前缀扫目录定位，不另建索引
export function createAttachmentStore(deps: { dataDir: string; warn?(message: string): void }): AttachmentStore {
  const warn = deps.warn ?? ((): void => undefined);

  function dirOf(conversationId: string): string | undefined {
    return isSafeId(conversationId) ? join(deps.dataDir, "attachments", conversationId) : undefined;
  }

  async function locate(conversationId: string, id: string): Promise<{ path: string; name: string } | undefined> {
    const dir = dirOf(conversationId);
    if (dir === undefined || !isSafeId(id)) return undefined;
    let names: string[];
    try {
      names = await fs.readdir(dir);
    } catch {
      return undefined;
    }
    const stored = names.find((candidate) => candidate.startsWith(`${id}-`));
    return stored === undefined ? undefined : { path: join(dir, stored), name: stored.slice(id.length + 1) };
  }

  async function save(conversationId: string, input: { name?: unknown; mimeType?: unknown; data?: unknown }): Promise<AttachmentMeta> {
    const dir = dirOf(conversationId);
    if (dir === undefined) throw new AttachmentError(400, "conversationId 不合法");
    const bytes = decodeBase64(input.data);
    const claimed = typeof input.mimeType === "string" ? input.mimeType.toLowerCase() : "";
    const sniffed = sniffImage(bytes);
    const image = sniffed !== undefined || claimed.startsWith("image/");
    if (bytes.length > (image ? ATTACHMENT_LIMITS.imageBytes : ATTACHMENT_LIMITS.fileBytes)) {
      throw new AttachmentError(413, image ? "图片不能超过 5MB" : "文件不能超过 20MB");
    }
    if (image && sniffed === undefined) throw new AttachmentError(415, "图片格式不支持或内容与类型不符");
    const id = randomUUID();
    const name = safeAttachmentName(input.name);
    await fs.mkdir(dir, { recursive: true });
    await fs.writeFile(join(dir, `${id}-${name}`), bytes, { mode: 0o600 });
    return { id, name, kind: image ? "image" : "file", mimeType: sniffed ?? claimed, size: bytes.length };
  }

  // 只读头部魔数定类型，不读全文：缩略图 GET 与 prompt 解析共用，图片 data 由 resolveAttachments 按需加载
  async function resolve(conversationId: string, id: string): Promise<PromptAttachment | undefined> {
    const found = await locate(conversationId, id);
    if (found === undefined) return undefined;
    const [header, stat] = await Promise.all([readHeader(found.path), fs.stat(found.path).catch(() => undefined)]);
    if (header === undefined || stat === undefined) return undefined;
    const sniffed = sniffImage(header);
    return {
      id,
      name: found.name,
      kind: sniffed === undefined ? "file" : "image",
      mimeType: sniffed ?? "application/octet-stream",
      size: stat.size,
      path: found.path,
    };
  }

  return {
    save,
    resolve,
    ensureStagingDir(conversationId) {
      const dir = dirOf(conversationId);
      if (dir !== undefined) mkdirSync(dir, { recursive: true });
      return dir;
    },
    read: (attachment) => fs.readFile(attachment.path),
    async remove(conversationId, id) {
      const found = await locate(conversationId, id);
      if (found === undefined) return false;
      try {
        await fs.unlink(found.path);
        return true;
      } catch {
        return false;
      }
    },
    async clear(conversationId) {
      const dir = dirOf(conversationId);
      if (dir === undefined) return;
      try {
        await fs.rm(dir, { recursive: true, force: true });
      } catch (error) {
        warn(`清理附件失败：${error}`);
      }
    },
  };
}

// 发消息前把 id 解析成暂存附件；图片此时才读全文转 base64，文件只带路径。
// 读失败同样归到 { error }：暂存文件被外部删掉是用户重新上传就能解决的事，不该报成 500
export async function resolveAttachments(
  store: AttachmentStore,
  conversationId: string,
  ids: readonly string[],
): Promise<PromptAttachment[] | { error: string }> {
  const resolved: PromptAttachment[] = [];
  for (const id of new Set(ids)) {
    const attachment = await store.resolve(conversationId, id);
    if (attachment === undefined) return { error: "附件不存在或已移除" };
    if (attachment.kind !== "image") {
      resolved.push(attachment);
      continue;
    }
    let data: string;
    try {
      data = (await store.read(attachment)).toString("base64");
    } catch {
      return { error: "附件读取失败，请重新上传" };
    }
    resolved.push({ ...attachment, data });
  }
  return resolved;
}

// 文本 + 文件暂存路径行（dsh-Go 同机制：文件不进内容，让 CLI 自己读）；图片由各驱动按自己的内容块内联
export function attachmentText(input: PromptInput): string {
  const attachments = input.attachments ?? [];
  return [input.text, ...attachments.filter((item) => item.kind === "file").map((item) => `Attached file: ${item.path}`)]
    .filter((line) => line.length > 0)
    .join("\n");
}
