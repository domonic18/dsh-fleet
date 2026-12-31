import type { DshClient } from "./client.js";

const BASELINE_TIMEOUT_MS = 3_000;

function stringSet(value: unknown): Set<string> {
  return new Set(Array.isArray(value) ? value.filter((item): item is string => typeof item === "string") : []);
}

export interface WorkspaceSets {
  readonly archived: ReadonlySet<string>;
  readonly pinned: ReadonlySet<string>;
  setArchived(ids: string[]): void;
  setPinned(ids: string[]): void;
  ready(): Promise<void>;
}

// 归档/置顶集合只在 workspace/follow 流里（session/list 不带，且归档的会话仍出现在 list 里）：
// 共享 client 建立后后台跟一条，首帧 baseline 给全量、之后每次变更推对应集合的全量；流随 client 作废
export function trackWorkspace(client: DshClient): WorkspaceSets {
  let archived = new Set<string>();
  let pinned = new Set<string>();
  let resolveReady: () => void = () => {};
  const ready = new Promise<void>((resolve) => {
    resolveReady = resolve;
  });
  const timer = setTimeout(resolveReady, BASELINE_TIMEOUT_MS);
  timer.unref();
  void (async () => {
    try {
      for await (const frame of client.followWorkspace()) {
        const source = frame.type === "baseline" ? frame.value : frame;
        if (source.archivedSessionIds !== undefined) archived = stringSet(source.archivedSessionIds);
        if (source.pinnedSessionIds !== undefined) pinned = stringSet(source.pinnedSessionIds);
        if (frame.type === "baseline") resolveReady();
      }
    } catch {
      /* 宿主没有 workspace/follow 或流断了：集合留空，归档的会话照常列出 */
    } finally {
      clearTimeout(timer);
      resolveReady();
    }
  })();
  return {
    get archived() {
      return archived;
    },
    get pinned() {
      return pinned;
    },
    setArchived(ids) {
      archived = new Set(ids);
    },
    setPinned(ids) {
      pinned = new Set(ids);
    },
    ready: () => ready,
  };
}
