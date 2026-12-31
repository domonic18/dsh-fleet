import type { PromptInput } from "../attachments.js";
import type { DeltaField, MetaPatch } from "./frames.js";
import type { Result } from "./result.js";
import type { TranscriptEvent } from "./transcript.js";

export interface ProtocolHooks {
  write(line: string): void;
  emit(event: TranscriptEvent): void;
  delta(itemId: string, field: DeltaField, delta: string): void;
  meta(patch: MetaPatch): void;
}

export interface ProtocolStartOptions {
  cwd: string;
  model?: string;
  permissionMode?: string;
  effort?: string;
  sessionRef?: string;
}

export type RespondResult = Result;

export interface Protocol {
  start(options: ProtocolStartOptions): void;
  prompt(input: PromptInput): void;
  respond(requestId: string, decision: Record<string, unknown>): RespondResult;
  cancel(): void;
  handleLine(line: string): void;
}

export interface Driver {
  protocol: Protocol;
  dispose(): void;
}

export interface DriverExitInfo {
  code: number | null;
  signal: NodeJS.Signals | null;
  error?: Error;
  stderrTail?: string;
}
