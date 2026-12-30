import { mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, truncateSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { createWorkspaceFiles } from "./workspace-files.js";
import { WorkspaceFileError } from "./workspace-files.js";

const DAY_MS = 24 * 60 * 60 * 1000;
const cleanups: (() => void)[] = [];

afterEach(() => {
  for (const cleanup of cleanups.splice(0)) cleanup();
});

function tempDir(prefix: string): string {
  const dir = mkdtempSync(join(tmpdir(), prefix));
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0]);

function setup() {
  const root = tempDir("fleet-files-root-");
  const dataDir = tempDir("fleet-files-data-");
  const outside = tempDir("fleet-files-outside-");
  const roots = [root];
  const files = createWorkspaceFiles({ dataDir, roots: () => roots });
  return { root, dataDir, outside, roots, files };
}

function status(action: () => unknown): number {
  try {
    action();
    return 200;
  } catch (error) {
    if (!(error instanceof WorkspaceFileError)) throw error;
    return error.status;
  }
}

describe("workspace-files read / image", () => {
  it("文本文件带内容（去 BOM）；图片按魔数 / SVG 识别；目录 400、不存在 404", async () => {
    const { root, files } = setup();
    const body = "# 标题\n正文";
    writeFileSync(join(root, "a.md"), `\uFEFF${body}`);
    writeFileSync(join(root, "p.png"), PNG);
    writeFileSync(join(root, "logo.svg"), '<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"/>');
    expect(files.read(join(root, "a.md"))).toEqual({
      kind: "text",
      path: join(root, "a.md"),
      name: "a.md",
      size: Buffer.byteLength(`\uFEFF${body}`),
      mtime: expect.any(Number),
      content: body,
      truncated: false,
    });
    expect(files.read(join(root, "p.png"))).toMatchObject({ kind: "image", name: "p.png" });
    expect(files.read(join(root, "logo.svg"))).toMatchObject({ kind: "image" });
    expect(files.image(join(root, "p.png")).mimeType).toBe("image/png");
    expect(files.image(join(root, "logo.svg")).mimeType).toBe("image/svg+xml");
    expect(status(() => files.read(join(root, "missing.md")))).toBe(404);
    expect(status(() => files.read(root))).toBe(400);
  });

  it("超大文本只读文件头并截在行边界；二进制与非 UTF-8 给 unsupported", () => {
    const { root, files } = setup();
    const line = `${"x".repeat(79)}\n`;
    writeFileSync(join(root, "big.log"), line.repeat(20000));
    const big = files.read(join(root, "big.log"));
    expect(big.kind).toBe("text");
    if (big.kind !== "text") return;
    expect(big.truncated).toBe(true);
    expect(big.content).toBe(line.repeat(2500));

    writeFileSync(join(root, "bin.dat"), Buffer.from([1, 0, 2, 3]));
    expect(files.read(join(root, "bin.dat"))).toMatchObject({ kind: "unsupported", reason: "binary" });
    writeFileSync(join(root, "gbk.txt"), Buffer.from([0xd6, 0xd0, 0xce, 0xc4]));
    expect(files.read(join(root, "gbk.txt"))).toMatchObject({ kind: "unsupported", reason: "not-utf8" });
    // 文件头截断处切在多字节字符中间：丢掉结尾残片仍按文本返回
    writeFileSync(join(root, "cut.txt"), Buffer.concat([Buffer.alloc(1_048_575, 0x61), Buffer.from("中")]));
    expect(files.read(join(root, "cut.txt"))).toMatchObject({ kind: "text", truncated: true });
  });

  it("image：非图片 415、超过 20MB 413", () => {
    const { root, files } = setup();
    writeFileSync(join(root, "note.txt"), "x");
    writeFileSync(join(root, "huge.png"), PNG);
    truncateSync(join(root, "huge.png"), 21 * 1024 * 1024);
    expect(status(() => files.image(join(root, "note.txt")))).toBe(415);
    expect(status(() => files.image(join(root, "huge.png")))).toBe(413);
    expect(status(() => files.image(root))).toBe(400);
  });
});

describe("workspace-files 路径限定在机器人目录内", () => {
  it("相对路径 400；目录之外 403；符号链接指向目录外：读 403，删链接本身可以", () => {
    const { root, outside, files } = setup();
    writeFileSync(join(outside, "secret.txt"), "secret");
    symlinkSync(join(outside, "secret.txt"), join(root, "alias.md"));
    symlinkSync(outside, join(root, "link-dir"));
    expect(status(() => files.read("relative/a.md"))).toBe(400);
    expect(status(() => files.read(join(outside, "secret.txt")))).toBe(403);
    expect(status(() => files.read(join(root, "alias.md")))).toBe(403);
    expect(status(() => files.create(join(root, "link-dir", "new.txt"), "file"))).toBe(403);
    expect(status(() => files.remove(join(root, "link-dir", "secret.txt")))).toBe(403);

    const ticket = files.remove(join(root, "alias.md"));
    expect(readFileSync(join(outside, "secret.txt"), "utf8")).toBe("secret");
    expect(files.restore(ticket.token)).toBe(join(root, "alias.md"));
  });

  it("根目录不能重命名 / 删除；目录注销后不再认作机器人目录", () => {
    const { root, roots, files } = setup();
    const path = files.create(join(root, "a.md"), "file");
    expect(status(() => files.rename(root, "x"))).toBe(400);
    expect(status(() => files.remove(root))).toBe(400);
    roots.length = 0;
    expect(status(() => files.read(path))).toBe(403);
    expect(status(() => files.create(join(root, "b.md"), "file"))).toBe(403);
  });
});

describe("workspace-files create / rename", () => {
  it("新建文件与文件夹；重名 409；父目录不存在 404", () => {
    const { root, files } = setup();
    expect(files.create(join(root, "new.md"), "file")).toBe(join(root, "new.md"));
    expect(readFileSync(join(root, "new.md"), "utf8")).toBe("");
    files.create(join(root, "docs"), "dir");
    expect(status(() => files.create(join(root, "docs"), "dir"))).toBe(409);
    expect(status(() => files.create(join(root, "docs", "a", "b.md"), "file"))).toBe(404);
    expect(status(() => files.create(root, "file"))).toBe(400);
  });

  it("名称校验：空、点、斜杠、首尾空格、控制字符、超长都拒绝；255 字节以内可用", () => {
    const { root, files } = setup();
    const target = files.create(join(root, "x"), "file");
    for (const name of ["", " ", ".", "..", "a/b", "a\\b", " x", "x ", "a\nb", "字".repeat(86)]) {
      expect(status(() => files.rename(target, name)), name).toBe(400);
    }
    expect(files.rename(target, "字".repeat(85))).toBe(join(root, "字".repeat(85)));
    // 不变名直接返回原路径
    expect(files.rename(join(root, "字".repeat(85)), "字".repeat(85))).toBe(join(root, "字".repeat(85)));
  });

  it("重命名返回新路径；目标已存在 409；源不存在 404", () => {
    const { root, files } = setup();
    const path = files.create(join(root, "old.md"), "file");
    files.create(join(root, "taken.md"), "file");
    symlinkSync(join(root, "nothing"), join(root, "broken-link"));
    expect(status(() => files.rename(path, "taken.md"))).toBe(409);
    // 断链也算占用，不能被悄悄盖掉
    expect(status(() => files.rename(path, "broken-link"))).toBe(409);
    expect(status(() => files.rename(join(root, "ghost.md"), "x.md"))).toBe(404);
    expect(files.rename(path, "new.md")).toBe(join(root, "new.md"));
    expect(status(() => files.read(path))).toBe(404);
  });
});

describe("workspace-files delete / restore / purge", () => {
  it("删除进回收站、撤销原路恢复；原位置被占 409；凭证不合法 400、失效 404", () => {
    const { root, files } = setup();
    mkdirSync(join(root, "pkg"));
    writeFileSync(join(root, "pkg", "index.js"), "export 1;");
    const ticket = files.remove(join(root, "pkg"));
    expect(ticket.path).toBe(join(root, "pkg"));
    expect(status(() => files.read(join(root, "pkg", "index.js")))).toBe(404);

    files.create(join(root, "pkg"), "dir");
    expect(status(() => files.restore(ticket.token))).toBe(409);
    rmSync(join(root, "pkg"), { recursive: true });
    expect(files.restore(ticket.token)).toBe(join(root, "pkg"));
    expect(readFileSync(join(root, "pkg", "index.js"), "utf8")).toBe("export 1;");
    expect(status(() => files.restore(ticket.token))).toBe(404);
    expect(status(() => files.restore("../../etc"))).toBe(400);
    expect(status(() => files.restore("0000000000000-nope"))).toBe(400);

    const file = files.remove(join(root, "pkg", "index.js"));
    expect(files.restore(file.token)).toBe(join(root, "pkg", "index.js"));
    expect(status(() => files.remove(join(root, "pkg", "index.js")))).toBe(200);
    expect(status(() => files.remove(join(root, "pkg", "index.js")))).toBe(404);
  });

  it("原目录已删除后无法恢复 409；机器人目录注销后恢复 403", () => {
    const { root, roots, files } = setup();
    files.create(join(root, "d"), "dir");
    writeFileSync(join(root, "d", "a.txt"), "a");
    const ticket = files.remove(join(root, "d", "a.txt"));
    rmSync(join(root, "d"), { recursive: true });
    expect(status(() => files.restore(ticket.token))).toBe(409);

    files.create(join(root, "d"), "dir");
    const second = files.remove(join(root, "d"));
    roots.length = 0;
    expect(status(() => files.restore(second.token))).toBe(403);
  });

  it("purgeTrash 只清过期条目（无元数据的孤儿按凭证时间戳）", () => {
    const { root, dataDir, files } = setup();
    const now = Date.now();
    writeFileSync(join(root, "a.txt"), "a");
    const fresh = files.remove(join(root, "a.txt"));
    const stale = `${now - 31 * DAY_MS}-00000000-0000-0000-0000-000000000000`;
    writeFileSync(join(dataDir, "trash", stale), "stale");
    writeFileSync(join(dataDir, "trash", `${stale}.json`), JSON.stringify({ path: join(root, "gone.txt"), deletedAt: now - 31 * DAY_MS }));

    files.purgeTrash(now + 1000);
    expect(files.restore(fresh.token)).toBe(join(root, "a.txt"));
    files.purgeTrash(now + 31 * DAY_MS);
    expect(status(() => files.restore(fresh.token))).toBe(404);
  });
});
