// 每条 /api/agents 路由的远端代理策略单一声明：替代原先散落在 remote-proxy 的 4 份平行 pathname 集合。
// 完备性由 remote-policy.test.ts 用真实路由表 keys（含 delegate 的 fs/git 子路由）全等核对：新增路由未声明即挂测试。
export type RemoteRouteMode = "aggregate" | "forward-json" | "forward-sse" | "forward-binary" | "local";

export interface RemoteRouteRule {
  mode: RemoteRouteMode;
  // 命中远端设备时直接拒绝（Agent 目录写与安装必须在本机进行）
  readonlyRemote?: boolean;
  // 业务主键字段名是 id（机器人/工作区/目录条目），其值带设备前缀需要参与 unscope
  entityId?: boolean;
  // 可按 path 映射到远端工作区归属（图片预览 GET fs/file、POST fs/* 与 git/*）
  pathMapped?: boolean;
  // 附件上传走放宽后的 28MB 请求体上限
  uploadBody?: boolean;
}

export const AGENT_ROUTE_REMOTE_POLICY: Readonly<Record<string, RemoteRouteRule>> = {
  "GET /api/agents/state": { mode: "aggregate" },
  "GET /api/agents/events": { mode: "forward-sse" },
  "GET /api/agents/attachment": { mode: "forward-binary" },
  "GET /api/agents/fs/file": { mode: "forward-binary", pathMapped: true },
  "GET /api/agents/conversation": { mode: "forward-json" },
  "GET /api/agents/workspace/memory": { mode: "forward-json", entityId: true },
  "GET /api/agents/install/status": { mode: "forward-json" },
  // 远端目录已合并进 /state 的 catalog，这里只回本地原始目录
  "GET /api/agents/directory": { mode: "local" },

  "POST /api/agents/attachment/remove": { mode: "forward-json" },
  "POST /api/agents/attachment/upload": { mode: "forward-json", uploadBody: true },
  "POST /api/agents/conversation/cancel": { mode: "forward-json" },
  "POST /api/agents/conversation/clearQueue": { mode: "forward-json" },
  "POST /api/agents/conversation/configure": { mode: "forward-json" },
  "POST /api/agents/conversation/create": { mode: "forward-json" },
  "POST /api/agents/conversation/delete": { mode: "forward-json" },
  "POST /api/agents/conversation/markSeen": { mode: "forward-json" },
  "POST /api/agents/conversation/pin": { mode: "forward-json" },
  "POST /api/agents/conversation/prompt": { mode: "forward-json" },
  "POST /api/agents/conversation/rename": { mode: "forward-json" },
  "POST /api/agents/conversation/respond": { mode: "forward-json" },
  "POST /api/agents/conversation/restore": { mode: "forward-json" },
  "POST /api/agents/directory/remove": { mode: "forward-json", readonlyRemote: true, entityId: true },
  "POST /api/agents/directory/save": { mode: "forward-json", readonlyRemote: true, entityId: true },
  "POST /api/agents/fs/create": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/fs/delete": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/fs/find": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/fs/list": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/fs/read": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/fs/rename": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/fs/restore": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/fs/tree": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/git/status": { mode: "forward-json", pathMapped: true },
  "POST /api/agents/install/start": { mode: "forward-json", readonlyRemote: true },
  "POST /api/agents/models": { mode: "forward-json" },
  "POST /api/agents/native-sessions/import": { mode: "forward-json" },
  "POST /api/agents/native-sessions/list": { mode: "forward-json" },
  "POST /api/agents/workspace/add": { mode: "forward-json" },
  "POST /api/agents/workspace/memory/write": { mode: "forward-json", entityId: true },
  "POST /api/agents/workspace/remove": { mode: "forward-json", entityId: true },
  "POST /api/agents/workspace/update": { mode: "forward-json", entityId: true },
};

export function agentRemoteRule(method: string, pathname: string): RemoteRouteRule | undefined {
  return AGENT_ROUTE_REMOTE_POLICY[`${method} ${pathname}`];
}
