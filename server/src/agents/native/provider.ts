import type { AgentKind, NativeSourceMeta, TranscriptEvent } from "../types.js";
import type { NativeSessionSummary } from "./claude-jsonl.js";

export interface NativeImportData {
  events: { at: string; event: TranscriptEvent }[];
  title: string;
  createdAt: string;
  updatedAt: string;
  preview?: string;
  nextMeta: NativeSourceMeta;
}

export interface NativeDeltaData {
  events: { at: string; event: TranscriptEvent }[];
  nextMeta: NativeSourceMeta;
  preview?: string;
  lastEventAt?: string;
}

// 原生历史来源插件契约：编排（去重、单飞、串行链与原子落库）在 native-sessions.ts，文件扫描与格式映射由 provider 提供
export interface NativeSourceProvider {
  readonly agentKind: AgentKind;
  readonly label: string;
  isValidSessionId(sessionId: string): boolean;
  isAllowedPath(path: string): boolean;
  scan(workspacePath: string): Promise<NativeSessionSummary[]>;
  locate(workspacePath: string, sessionId: string): string | undefined;
  // fleet 自己在 --resume 中写回合时把水位推到当前位置跳过自写内容；无可推进返回 undefined
  advanceOwnTurnOffset(meta: NativeSourceMeta): NativeSourceMeta | undefined;
  readInitial(input: { path: string; sessionId: string; fallbackAt: string }): Promise<NativeImportData>;
  // 增量读取：无新增完整行时返回 undefined（水位由服务在串行链内推进）
  readDelta(meta: NativeSourceMeta, fallbackAt: string): Promise<NativeDeltaData | undefined>;
}
