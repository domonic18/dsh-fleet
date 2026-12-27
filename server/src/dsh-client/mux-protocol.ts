import type { MuxClientFrame, MuxServerFrame } from "./types.js";

export class MuxProtocolError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "MuxProtocolError";
  }
}

export function encodeFrame(frame: MuxClientFrame): string {
  return JSON.stringify(frame);
}

export function decodeFrame(text: string): MuxServerFrame {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new MuxProtocolError("帧不是合法 JSON");
  }
  const frame = parsed as Partial<MuxServerFrame>;
  if (typeof frame.streamId !== "string" || frame.streamId.length === 0) {
    throw new MuxProtocolError("帧缺 streamId");
  }
  if (frame.type === "item" || frame.type === "end") return frame as MuxServerFrame;
  if (frame.type === "error" && typeof frame.error?.code === "string") return frame as MuxServerFrame;
  throw new MuxProtocolError(`未知帧类型：${String(frame.type)}`);
}
