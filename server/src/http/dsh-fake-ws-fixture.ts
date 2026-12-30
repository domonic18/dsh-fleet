// 假 DSH 的 WebSocket 帧编解码（RFC 6455 文本帧最小实现）
export const WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

export interface WsFrame {
  opcode: number;
  payload: Buffer;
}

export function encodeText(text: string): Buffer {
  const payload = Buffer.from(text, "utf8");
  if (payload.length < 126) return Buffer.concat([Buffer.from([0x81, payload.length]), payload]);
  const header = Buffer.alloc(4);
  header[0] = 0x81;
  header[1] = 126;
  header.writeUInt16BE(payload.length, 2);
  return Buffer.concat([header, payload]);
}

export function decodeFrames(buffer: Buffer): { frames: WsFrame[]; rest: Buffer } {
  const frames: WsFrame[] = [];
  let offset = 0;
  while (offset + 2 <= buffer.length) {
    const opcode = buffer.readUInt8(offset) & 0x0f;
    const masked = (buffer.readUInt8(offset + 1) & 0x80) !== 0;
    let length = buffer.readUInt8(offset + 1) & 0x7f;
    let headerSize = 2;
    if (length === 126) {
      if (offset + 4 > buffer.length) break;
      length = buffer.readUInt16BE(offset + 2);
      headerSize = 4;
    } else if (length === 127) {
      if (offset + 10 > buffer.length) break;
      length = Number(buffer.readBigUInt64BE(offset + 2));
      headerSize = 10;
    }
    const maskSize = masked ? 4 : 0;
    if (offset + headerSize + maskSize + length > buffer.length) break;
    const mask = masked ? buffer.subarray(offset + headerSize, offset + headerSize + 4) : undefined;
    const payload = Buffer.from(buffer.subarray(offset + headerSize + maskSize, offset + headerSize + maskSize + length));
    if (mask !== undefined) {
      for (let i = 0; i < payload.length; i += 1) payload.writeUInt8(payload.readUInt8(i) ^ mask.readUInt8(i % 4), i);
    }
    frames.push({ opcode, payload });
    offset += headerSize + maskSize + length;
  }
  return { frames, rest: buffer.subarray(offset) };
}

