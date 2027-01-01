import { appendFileSync, mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { claudeProjectRoots, findWorkspaceSessionFile, isPathUnderRoots, readCompleteLinesFrom, scanWorkspaceSessions } from "./claude-fs.js";

const cleanups: string[] = [];
const SID1 = "11111111-1111-4111-8111-111111111111";
const SID2 = "22222222-2222-4222-8222-222222222222";

function makeTmp(): string {
  const dir = mkdtempSync(join(tmpdir(), "native-fs-"));
  cleanups.push(dir);
  return dir;
}

afterEach(() => {
  for (const dir of cleanups.splice(0)) rmSync(dir, { recursive: true, force: true });
});

describe("claude-fs 原生目录扫描与字节增量读取", () => {
  it("编码桶目录 + realpath cwd 精确核验：排除别的 cwd、非 UUID 文件与子目录同名文件", () => {
    const root = makeTmp();
    const ws = join(root, "work space");
    mkdirSync(ws);
    const other = join(root, "other");
    mkdirSync(other);
    const config = join(root, "claude-config");
    const bucket = join(config, "projects", ws.replace(/[^a-zA-Z0-9]/g, "-"));
    mkdirSync(bucket, { recursive: true });
    const env = { CLAUDE_CONFIG_DIR: config };
    const roots = claudeProjectRoots(env, join(root, "nohome"));
    expect(roots).toEqual([join(config, "projects"), join(root, "nohome", ".claude", "projects")]);

    writeFileSync(join(bucket, `${SID1}.jsonl`), `${JSON.stringify({ type: "user", cwd: ws, timestamp: "2026-12-01T00:00:00.000Z", message: { content: "在目标目录的提问" } })}\n`);
    writeFileSync(join(bucket, `${SID2}.jsonl`), `${JSON.stringify({ type: "user", cwd: other, timestamp: "2026-12-02T00:00:00.000Z", message: { content: "别的目录" } })}\n`);
    writeFileSync(join(bucket, "notes.jsonl"), JSON.stringify({ cwd: ws }) + "\n");
    mkdirSync(join(bucket, "33333333-3333-4333-8333-333333333333"));
    writeFileSync(join(bucket, "33333333-3333-4333-8333-333333333333", "inner.jsonl"), JSON.stringify({ cwd: ws }) + "\n");

    const list = scanWorkspaceSessions([roots[0]!], ws);
    expect(list.map((s) => s.sessionId)).toEqual([SID1]);
    expect(list[0]?.title).toBe("在目标目录的提问");
    expect(list[0]?.updatedAt).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/);
    expect(findWorkspaceSessionFile([roots[0]!], ws, SID2)).toBeUndefined();
    expect(isPathUnderRoots(join(bucket, `${SID1}.jsonl`), [roots[0]!])).toBe(true);
    expect(isPathUnderRoots(join(other, "x.jsonl"), [roots[0]!])).toBe(false);
  });

  it("软链路径工作区（/var -> /private/var 形态）通过 realpath 对齐 cwd，超长桶前缀匹配", () => {
    const root = makeTmp();
    const realLong = join(root, "a".repeat(230));
    mkdirSync(realLong);
    const linkLong = join(root, "link-long");
    symlinkSync(realLong, linkLong);
    const config = join(root, "cfg");
    const encoded = realpathSync(linkLong).replace(/[^a-zA-Z0-9]/g, "-");
    const bucket = join(config, "projects", `${encoded.slice(0, 200)}-ab12cd`);
    mkdirSync(bucket, { recursive: true });
    const file = join(bucket, `${SID1}.jsonl`);
    writeFileSync(file, `${JSON.stringify({ type: "user", cwd: linkLong, timestamp: "2026-12-01T00:00:00.000Z", message: { content: "软链目录" } })}\n`);
    const roots = [join(config, "projects")];
    expect(findWorkspaceSessionFile(roots, linkLong, SID1)).toBe(file);
    // 前缀命中超长编码桶，但 JSONL 内 cwd 不属于目标工作区时必须排除
    const decoy = join(config, "projects", `${encoded.slice(0, 200)}-zz99zz`);
    mkdirSync(decoy);
    writeFileSync(join(decoy, `${SID2}.jsonl`), JSON.stringify({ type: "user", cwd: join(root, "nowhere"), message: { content: "x" } }) + "\n");
    expect(findWorkspaceSessionFile(roots, linkLong, SID2)).toBeUndefined();
  });

  it("readCompleteLinesFrom 只消费换行结尾的完整行，半行留待下次；文件截断回卷重读", () => {
    const dir = makeTmp();
    const file = join(dir, "s.jsonl");
    writeFileSync(file, '{"a":1}\n{"a":2}\n{"a":');
    const first = readCompleteLinesFrom(file, 0, 1024);
    expect(first.lines).toEqual(['{"a":1}', '{"a":2}']);
    expect(first.nextOffset).toBe(16);
    appendFileSync(file, "3}\n");
    const second = readCompleteLinesFrom(file, first.nextOffset, 1024);
    expect(second.lines).toEqual(['{"a":3}']);
    expect(second.nextOffset).toBe(24);
    expect(readCompleteLinesFrom(file, second.nextOffset + 100, 1024).nextOffset).toBe(24);
  });
});
