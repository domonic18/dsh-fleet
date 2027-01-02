import { describe, expect, it } from "vitest";
import type { AgentsService } from "../agents/service.js";
import { createAgentsRoutes } from "./agents-routes.js";
import { AGENT_ROUTE_REMOTE_POLICY, agentRemoteRule } from "./remote-policy.js";

describe("AGENT_ROUTE_REMOTE_POLICY", () => {
  it("覆盖 /api/agents 真实路由表全部键（含 delegate 的 fs/git 路由），无多写无遗漏", () => {
    const routes = createAgentsRoutes({} as unknown as AgentsService);
    expect(routes.keys.length).toBe(40);
    expect(Object.keys(AGENT_ROUTE_REMOTE_POLICY).sort()).toEqual([...routes.keys].sort());
  });

  it("目录写与安装写标 readonlyRemote，业务 id 字段标 entityId，无平行散落规则", () => {
    expect(agentRemoteRule("POST", "/api/agents/directory/save")?.readonlyRemote).toBe(true);
    expect(agentRemoteRule("POST", "/api/agents/install/start")?.readonlyRemote).toBe(true);
    expect(agentRemoteRule("POST", "/api/agents/install/status")).toBeUndefined();
    expect(agentRemoteRule("GET", "/api/agents/install/status")?.readonlyRemote).toBeUndefined();
    expect(agentRemoteRule("POST", "/api/agents/workspace/remove")?.entityId).toBe(true);
    expect(agentRemoteRule("POST", "/api/agents/conversation/prompt")?.entityId).toBeUndefined();
  });
});
