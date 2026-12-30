import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { AGENTS, setup } from "../agents/manager-fixture.js";
import type { SetupCtx } from "../agents/manager-fixture.js";
import type { AgentsService } from "../agents/service.js";
import type { CatalogItem } from "../agents/types.js";
import { createAgentsService, createAgentsState } from "../agents/service.js";
import { createFleetServer, listen } from "../server.js";

// fixture manager 接进真实 HTTP 服务，供 /api/agents 路由层测试共用；cleanups 由测试文件收集并在 afterEach 释放
export async function startAgentsServer(cleanups: (() => Promise<void>)[]): Promise<{ base: URL; ctx: SetupCtx; service: AgentsService }> {
  const ctx = setup();
  const root = mkdtempSync(join(tmpdir(), "fleet-routes-"));
  const real = createAgentsService({ dataDir: root, warn: () => {} });
  cleanups.push(async () => {
    real.dispose();
    rmSync(root, { recursive: true, force: true });
  });
  const catalog = async (): Promise<CatalogItem[]> => Object.values(AGENTS).map((agent) => agent.item);
  const service: AgentsService = {
    ...real,
    manager: ctx.manager,
    attachments: ctx.attachments,
    state: () => createAgentsState({ manager: ctx.manager, catalog, dataDir: "/tmp/fleet-agents-test" }),
    catalog,
    models: async (agentId) => {
      const agent = AGENTS[agentId];
      return agent === undefined ? undefined : (agent.entry.models ?? []).map((id) => ({ id }));
    },
    startInstall: (agentId) => (agentId === "claude-code" ? { ok: true } : { ok: false, error: "该 Agent 不支持在此主机一键安装" }),
    installStatus: (agentId) => ({ agentId, running: false, stage: "idle", lines: [] }),
    dataDir: "/tmp/fleet-agents-test",
  };
  const server = createFleetServer({ agents: service });
  cleanups.push(() => new Promise((resolve) => server.close(() => resolve())));
  const base = await listen(server);
  return { base, ctx, service };
}
