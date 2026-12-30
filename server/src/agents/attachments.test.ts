import { mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { ATTACHMENT_LIMITS, attachmentText, createAttachmentStore, resolveAttachments, safeAttachmentName, sniffImage } from "./attachments.js";
import type { AttachmentStore, PromptAttachment } from "./attachments.js";

const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d]);
const JPEG = Buffer.from([0xff, 0xd8, 0xff, 0xe0]);
const GIF = Buffer.from("GIF89a");
const WEBP = Buffer.concat([Buffer.from("RIFF"), Buffer.alloc(4), Buffer.from("WEBP")]);

const dirs: string[] = [];

function store() {
  const dataDir = mkdtempSync(join(tmpdir(), "aw-att-"));
  dirs.push(dataDir);
  return { dataDir, attachments: createAttachmentStore({ dataDir }) };
}

afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

describe("sniffImage", () => {
  it("以魔数判定 png/jpeg/gif/webp，其余与过短输入返回 undefined", () => {
    expect(sniffImage(PNG)).toBe("image/png");
    expect(sniffImage(JPEG)).toBe("image/jpeg");
    expect(sniffImage(GIF)).toBe("image/gif");
    expect(sniffImage(Buffer.from("GIF87a"))).toBe("image/gif");
    expect(sniffImage(WEBP)).toBe("image/webp");
    expect(sniffImage(Buffer.from("RIFF1234WAVE"))).toBeUndefined();
    expect(sniffImage(Buffer.from("hello world!"))).toBeUndefined();
    expect(sniffImage(PNG.subarray(0, 7))).toBeUndefined();
    expect(sniffImage(Buffer.alloc(0))).toBeUndefined();
  });
});

describe("safeAttachmentName", () => {
  it("只取文件名部分，去分隔符与控制字符，超长截断，空值回落 file", () => {
    expect(safeAttachmentName("../../etc/passwd")).toBe("passwd");
    expect(safeAttachmentName("C:\\dir\\x.txt")).toBe("x.txt");
    expect(safeAttachmentName("a\x00b\n c.txt")).toBe("ab c.txt");
    expect(safeAttachmentName("x".repeat(300))).toHaveLength(120);
    expect(safeAttachmentName("图".repeat(130))).toHaveLength(120);
    expect(safeAttachmentName("")).toBe("file");
    expect(safeAttachmentName(".")).toBe("file");
    expect(safeAttachmentName("..")).toBe("file");
    expect(safeAttachmentName(42)).toBe("file");
    expect(safeAttachmentName("  .  ")).toBe("file");
  });
});

describe("attachment store", () => {
  it("save/resolve/read/remove/clear：图片按魔数定型，文件用声明类型", async () => {
    const { attachments, dataDir } = store();
    const png = await attachments.save("c1", { name: "../shot.png", mimeType: "image/png", data: PNG.toString("base64") });
    expect(png).toMatchObject({ name: "shot.png", kind: "image", mimeType: "image/png", size: PNG.length });
    expect(png.id).toMatch(/^[0-9a-f-]{36}$/);
    const note = await attachments.save("c1", { name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") });
    expect(note).toMatchObject({ name: "notes.txt", kind: "file", mimeType: "text/plain", size: 2 });
    expect(readdirSync(join(dataDir, "attachments", "c1"))).toHaveLength(2);

    const resolved = await attachments.resolve("c1", png.id);
    expect(resolved).toEqual({ ...png, path: join(dataDir, "attachments", "c1", `${png.id}-shot.png`) });
    expect((await attachments.read(resolved!)).equals(PNG)).toBe(true);

    expect(await attachments.remove("c1", png.id)).toBe(true);
    expect(await attachments.resolve("c1", png.id)).toBeUndefined();
    expect(await attachments.remove("c1", png.id)).toBe(false);
    expect(await attachments.resolve("c1", "missing")).toBeUndefined();

    await attachments.clear("c1");
    expect(await attachments.resolve("c1", note.id)).toBeUndefined();
  });

  it("声明 image/ 但魔数不符拒绝 415；未声明 image/ 但字节是图片则按图片收", async () => {
    const { attachments } = store();
    await expect(attachments.save("c1", { name: "fake.png", mimeType: "image/png", data: Buffer.from("not an image").toString("base64") })).rejects.toMatchObject({ status: 415 });
    await expect(attachments.save("c1", { name: "fake.bmp", mimeType: "image/bmp", data: Buffer.from("BM").toString("base64") })).rejects.toMatchObject({ status: 415 });
    const sniffed = await attachments.save("c1", { name: "blob.bin", mimeType: "application/octet-stream", data: JPEG.toString("base64") });
    expect(sniffed).toMatchObject({ kind: "image", mimeType: "image/jpeg" });
  });

  it("拒绝空内容、非法 base64 与非法 conversationId", async () => {
    const { attachments } = store();
    await expect(attachments.save("c1", { data: "" })).rejects.toMatchObject({ status: 400, message: "附件内容须为 base64 字符串" });
    await expect(attachments.save("c1", { data: "%%%not-base64%%%" })).rejects.toMatchObject({ status: 400 });
    await expect(attachments.save("c1", { data: "aGVsbG8" })).rejects.toMatchObject({ status: 400 });
    await expect(attachments.save("c1", { data: "=" })).rejects.toMatchObject({ status: 400, message: "附件内容不是合法 base64" });
    await expect(attachments.save("c1", { data: 42 })).rejects.toMatchObject({ status: 400 });
    await expect(attachments.save("../escape", { data: PNG.toString("base64") })).rejects.toMatchObject({ status: 400, message: "conversationId 不合法" });
  });

  it("图片超 5MB、文件超 20MB 各自 413", async () => {
    const { attachments } = store();
    const bigPng = Buffer.concat([PNG, Buffer.alloc(ATTACHMENT_LIMITS.imageBytes)]);
    await expect(attachments.save("c1", { name: "big.png", mimeType: "image/png", data: bigPng.toString("base64") })).rejects.toMatchObject({ status: 413, message: "图片不能超过 5MB" });
    const bigFile = Buffer.alloc(ATTACHMENT_LIMITS.fileBytes + 1, 0x20);
    await expect(attachments.save("c1", { name: "big.txt", mimeType: "text/plain", data: bigFile.toString("base64") })).rejects.toMatchObject({ status: 413, message: "文件不能超过 20MB" });
    const okFile = Buffer.alloc(ATTACHMENT_LIMITS.fileBytes, 0x20);
    expect((await attachments.save("c1", { name: "ok.txt", mimeType: "text/plain", data: okFile.toString("base64") })).kind).toBe("file");
  });

  it("非法 id 不会拼出目录穿越", async () => {
    const { attachments } = store();
    expect(await attachments.resolve("c1", "../../etc")).toBeUndefined();
    expect(await attachments.remove("c1", "a/b")).toBe(false);
    await attachments.clear("../../etc");
  });
});

describe("resolveAttachments", () => {
  it("去重解析：图片带 base64 data，文件只带路径；任一缺失整体报错", async () => {
    const { attachments } = store();
    const png = await attachments.save("c1", { name: "shot.png", mimeType: "image/png", data: PNG.toString("base64") });
    const note = await attachments.save("c1", { name: "notes.txt", mimeType: "text/plain", data: Buffer.from("hi").toString("base64") });
    const resolved = await resolveAttachments(attachments, "c1", [png.id, note.id, png.id]);
    expect(Array.isArray(resolved)).toBe(true);
    expect(resolved).toHaveLength(2);
    const [first, second] = resolved as PromptAttachment[];
    expect(first).toMatchObject({ id: png.id, kind: "image", data: PNG.toString("base64") });
    expect(second).toMatchObject({ id: note.id, kind: "file" });
    expect(second).not.toHaveProperty("data");
    expect(await resolveAttachments(attachments, "c1", [png.id, "missing"])).toEqual({ error: "附件不存在或已移除" });
    expect(await resolveAttachments(attachments, "c1", [])).toEqual([]);
  });

  it("图片暂存文件读不出来：归到 { error }，不抛给调用方变成 500", async () => {
    const { attachments } = store();
    const png = await attachments.save("c1", { name: "shot.png", mimeType: "image/png", data: PNG.toString("base64") });
    const unreadable: AttachmentStore = { ...attachments, read: async () => Promise.reject(new Error("EIO")) };
    expect(await resolveAttachments(unreadable, "c1", [png.id])).toEqual({ error: "附件读取失败，请重新上传" });
  });
});

describe("attachmentText", () => {
  it("文本在前，文件按序追加路径行，图片不进文本", () => {
    expect(attachmentText({ text: "看看", attachments: [
      { id: "a", name: "x.png", kind: "image", mimeType: "image/png", size: 1, path: "/s/x.png", data: "AA" },
      { id: "b", name: "n.txt", kind: "file", mimeType: "text/plain", size: 1, path: "/s/n.txt" },
    ] })).toBe("看看\nAttached file: /s/n.txt");
    expect(attachmentText({ text: "" })).toBe("");
    expect(attachmentText({ text: "hi" })).toBe("hi");
  });
});
