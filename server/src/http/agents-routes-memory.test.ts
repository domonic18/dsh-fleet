import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { WorkspaceRecord } from "../agents/types.js";
import { afterEach, describe, expect, it } from "vitest";
import { startAgentsServer } from "./agents-routes-fixture.js";
import { json, post, raw } from "./http-fixture.js";

const cleanups: (() => Promise<void>)[] = [];

afterEach(async () => {
  for (const cleanup of cleanups.splice(0)) await cleanup();
});

describe("workspace memory routes", () => {
  it("读空 → 写入落盘并生成 CLAUDE.md → 清空删除；缺参 400、未知 404、目录不存在 404", async () => {
    const { base } = await startAgentsServer(cleanups);
    expect((await raw(base, "GET", "/api/agents/workspace/memory")).status).toBe(400);
    const missing = await raw(base, "GET", "/api/agents/workspace/memory?id=id-none");
    expect(missing.status).toBe(404);
    expect(json(missing.text).error).toBe("工作区不存在");

    const dir = mkdtempSync(join(tmpdir(), "fleet-memory-route-"));
    cleanups.push(async () => rmSync(dir, { recursive: true, force: true }));
    const id = (json((await post(base, "/api/agents/workspace/add", { path: dir })).text).workspace as WorkspaceRecord).id;
    const empty = json((await raw(base, "GET", `/api/agents/workspace/memory?id=${id}`)).text);
    expect(empty).toEqual({
      ok: true,
      memory: { path: join(dir, "AGENTS.md"), exists: false, content: "", claudeMd: { exists: false, importsAgents: false } },
    });

    expect((await post(base, "/api/agents/workspace/memory/write", { id, content: 1 })).status).toBe(400);
    const written = json((await post(base, "/api/agents/workspace/memory/write", { id, content: "- 用 pnpm\n" })).text);
    expect(written.ok).toBe(true);
    expect((written.memory as { claudeMd: { importsAgents: boolean } }).claudeMd.importsAgents).toBe(true);
    expect(readFileSync(join(dir, "AGENTS.md"), "utf8")).toBe("- 用 pnpm\n");
    expect(readFileSync(join(dir, "CLAUDE.md"), "utf8")).toBe("@AGENTS.md\n");

    const cleared = json((await post(base, "/api/agents/workspace/memory/write", { id, content: "" })).text);
    expect((cleared.memory as { exists: boolean }).exists).toBe(false);
    expect(existsSync(join(dir, "AGENTS.md"))).toBe(false);

    const gone = json((await post(base, "/api/agents/workspace/add", { path: join(dir, "gone") })).text);
    const goneDir = await raw(base, "GET", `/api/agents/workspace/memory?id=${(gone.workspace as WorkspaceRecord).id}`);
    expect(goneDir.status).toBe(404);
    expect(json(goneDir.text).error).toBe("工作区目录不存在");
  });
});
