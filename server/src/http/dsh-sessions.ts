import type { DshClient, SessionRef } from "../dsh-client/client.js";
import type { EngineSessionItem } from "../dsh-client/types.js";
import type { WorkspaceSets } from "../dsh-client/workspace-tracker.js";

export interface SessionSummary {
  sessionId: string;
  cwd?: string;
  title?: string;
  pinned?: boolean;
}

export interface SessionsResult {
  sessions: SessionSummary[];
  source: "engine" | "registry";
}

export interface SessionDirectory {
  // 引擎会话 + 注册表合并，按归档集合过滤
  list(live: DshClient): Promise<SessionsResult>;
  // 只有注册表（引擎没连上、或 session/list 不可用）
  registryResult(): SessionsResult;
  register(ref: SessionRef): void;
  rename(live: DshClient, sessionId: string, title: string): Promise<string>;
  archive(live: DshClient, sessionId: string): Promise<void>;
  unarchive(live: DshClient, sessionId: string): Promise<void>;
  pin(live: DshClient, sessionId: string, pinned: boolean): Promise<void>;
}

// 会话目录：注册表（引擎会话列表里没有的会话补进来）+ 归档/置顶集合 + 会话管理动作
export function createSessionDirectory(sets: () => WorkspaceSets | undefined): SessionDirectory {
  let listSupported: boolean | undefined;
  const registry = new Map<string, SessionSummary>();

  function isArchived(sessionId: string): boolean {
    return sets()?.archived.has(sessionId) ?? false;
  }

  function registryResult(): SessionsResult {
    return { sessions: [...registry.values()].filter((session) => !isArchived(session.sessionId)), source: "registry" };
  }

  function toSummary(item: EngineSessionItem, pinned: boolean): SessionSummary {
    const title = item.projections?.values?.title;
    return {
      sessionId: item.sessionId,
      ...(typeof item.cwd === "string" && item.cwd.length > 0 ? { cwd: item.cwd } : {}),
      ...(typeof title === "string" && title.length > 0 ? { title } : {}),
      ...(pinned ? { pinned: true } : {}),
    };
  }

  // session/list 不一定存在：首次拿到活 client 探测一次，失败即永久回退注册表；
  // 归档的会话仍会出现在引擎 list 里，按 workspace/follow 的集合过滤（首帧最多等 3s）
  async function list(live: DshClient): Promise<SessionsResult> {
    if (listSupported === false) return registryResult();
    try {
      const items = await live.listSessions();
      listSupported = true;
      const workspace = sets();
      await workspace?.ready();
      const merged = new Map<string, SessionSummary>();
      for (const item of items) {
        if (isArchived(item.sessionId)) continue;
        merged.set(item.sessionId, toSummary(item, workspace?.pinned.has(item.sessionId) ?? false));
      }
      for (const [sessionId, session] of registry) {
        if (!merged.has(sessionId) && !isArchived(sessionId)) merged.set(sessionId, session);
      }
      return { sessions: [...merged.values()], source: "engine" };
    } catch (error) {
      if (listSupported === undefined) {
        listSupported = false;
        return registryResult();
      }
      throw error;
    }
  }

  function register(ref: SessionRef): void {
    registry.set(ref.sessionId, ref.cwd === undefined ? { sessionId: ref.sessionId } : { sessionId: ref.sessionId, cwd: ref.cwd });
  }

  // 归档/置顶响应带全量集合，直接写回省得等 follow 帧
  function archive(live: DshClient, sessionId: string): Promise<void> {
    return live.archiveSession(sessionId).then((archived) => {
      sets()?.setArchived(archived);
    });
  }

  function unarchive(live: DshClient, sessionId: string): Promise<void> {
    return live.unarchiveSession(sessionId).then((archived) => {
      sets()?.setArchived(archived);
    });
  }

  function pin(live: DshClient, sessionId: string, pinned: boolean): Promise<void> {
    return live.pinSession(sessionId, pinned).then((current) => {
      sets()?.setPinned(current);
    });
  }

  return {
    list,
    registryResult,
    register,
    rename: (live, sessionId, title) => live.renameSession(sessionId, title),
    archive,
    unarchive,
    pin,
  };
}
