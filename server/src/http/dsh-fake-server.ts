// 测试夹具：最小假 DSH 引擎（/connect 换 cookie + 信封 JSON + WS mux），只为桥接层单测服务
import { createHash } from "node:crypto";
import { createServer, type IncomingMessage, type Server } from "node:http";
import type { Duplex } from "node:stream";

const WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

interface WsFrame {
  opcode: number;
  payload: Buffer;
}

interface FollowStream {
  streamId: string;
  socket: Duplex;
}

export interface FakeDsh {
  endpoint: { port: number; token: string };
  connects: number;
  apiCalls: { method: string; args: unknown }[];
  followStreams: FollowStream[];
  workspaceStreams: FollowStream[];
  cancels: string[];
  sessionList: "ok" | "error" | "absent";
  // 归档时若命中则拒绝 workspace/session-active（镜像宿主对运行中会话的约束）
  runningSession: string | undefined;
  push(streamIndex: number, value: unknown): void;
  endStream(streamIndex: number): void;
  killSockets(): void;
  revokeCookies(): void;
  close(): Promise<void>;
}

function encodeText(text: string): Buffer {
  const payload = Buffer.from(text, "utf8");
  if (payload.length < 126) return Buffer.concat([Buffer.from([0x81, payload.length]), payload]);
  const header = Buffer.alloc(4);
  header[0] = 0x81;
  header[1] = 126;
  header.writeUInt16BE(payload.length, 2);
  return Buffer.concat([header, payload]);
}

function decodeFrames(buffer: Buffer): { frames: WsFrame[]; rest: Buffer } {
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

function readBody(request: IncomingMessage): Promise<string> {
  return new Promise((resolve) => {
    let text = "";
    request.setEncoding("utf8");
    request.on("data", (chunk: string) => {
      text += chunk;
    });
    request.on("end", () => resolve(text));
  });
}

export async function startFakeDsh(): Promise<FakeDsh> {
  const token = `fake-token-${String(process.pid)}`;
  const cookies = new Set<string>();
  const sockets = new Set<Duplex>();
  const apiCalls: { method: string; args: unknown }[] = [];
  const followStreams: FollowStream[] = [];
  const workspaceStreams: FollowStream[] = [];
  const cancels: string[] = [];
  let connects = 0;
  let sessionCounter = 0;
  const state = { sessionList: "ok" as "ok" | "error" | "absent", runningSession: undefined as string | undefined };
  // 镜像宿主会话状态：title 经 session/rename 写入、归档/置顶集合经 workspace/* 维护并经 follow 流推送
  const titles = new Map<string, string>([["s-engine-1", "引擎会话"]]);
  const cwds = new Map<string, string>([["s-engine-1", "/engine"]]);
  const archived = new Set<string>();
  const pinned = new Set<string>();
  const rpcSeq = new Map<string, number>();

  function sendFrame(socket: Duplex, frame: unknown): void {
    if (socket.destroyed) return;
    socket.write(encodeText(JSON.stringify(frame)));
  }

  function pushWorkspace(frame: unknown): void {
    for (const stream of workspaceStreams) sendFrame(stream.socket, { type: "item", streamId: stream.streamId, value: frame });
  }

  const server: Server = createServer((request, response) => {
    void (async () => {
      const url = new URL(request.url ?? "/", "http://fake");
      if (url.pathname === "/connect") {
        if (url.searchParams.get("token") !== token) {
          response.writeHead(403).end();
          return;
        }
        connects += 1;
        const cookie = `dshfake=${String(connects)}`;
        cookies.add(cookie);
        response.writeHead(302, { "set-cookie": `${cookie}; Path=/; HttpOnly`, location: "/" }).end();
        return;
      }
      if (url.pathname.startsWith("/api/")) {
        const cookie = String(request.headers.cookie ?? "");
        if (!cookies.has(cookie)) {
          response.writeHead(401).end();
          return;
        }
        const method = url.pathname.slice("/api/".length);
        const body = JSON.parse(await readBody(request)) as { rpcId: string; method: string; payload: { args: unknown } };
        apiCalls.push({ method: body.method, args: body.payload.args });
        const envelope = (value: unknown) => {
          response.writeHead(200, { "content-type": "application/json" });
          response.end(JSON.stringify({ type: "server-response", rpcId: body.rpcId, result: { ok: true, value } }));
        };
        const fail = (code: string, message: string, details?: unknown) => {
          response.writeHead(200, { "content-type": "application/json" });
          response.end(JSON.stringify({ type: "server-response", rpcId: body.rpcId, result: { ok: false, error: { code, message, details } } }));
        };
        const args = (body.payload.args ?? {}) as Record<string, unknown>;
        if (method === "session/list") {
          if (state.sessionList === "absent") {
            response.writeHead(404).end();
            return;
          }
          if (state.sessionList === "error") {
            fail("method/not-found", "session/list 不存在");
            return;
          }
          if (typeof args._request !== "object" || args._request === null) {
            fail("gateway/arguments-invalid", 'typert gateway: session/list: args fields do not match the descriptor: missing "_request"');
            return;
          }
          envelope({
            items: [...cwds.keys()].map((sessionId) => {
              const cwd = cwds.get(sessionId);
              return {
                sessionId,
                ...(cwd ? { cwd } : {}),
                running: state.runningSession === sessionId,
                projections: { values: { title: titles.get(sessionId) ?? null } },
              };
            }),
          });
          return;
        }
        if (method === "models/catalog") {
          envelope({ default: { provider: "fake-provider", model: "fake-1" }, routableProviders: ["fake-provider"], groups: [], failures: [] });
          return;
        }
        if (method === "permissionPresets/catalog") {
          envelope({
            options: [
              { value: "default", name: "默认" },
              { value: "danger-full-access", name: "完全访问", description: "不询问直接执行" },
            ],
            defaultOptions: [],
            defaultPreset: "default",
          });
          return;
        }
        if (method === "permissionPresets/set") {
          const { sessionId, preset } = (args.request ?? {}) as { sessionId?: string; preset?: string };
          if (typeof sessionId !== "string" || !cwds.has(sessionId) || (preset !== "default" && preset !== "danger-full-access")) {
            fail("gateway/bad-request", `permission preset "${String(preset)}" is not available`);
            return;
          }
          envelope({ currentValue: preset });
          return;
        }
        if (method === "session/updateQueue") {
          const { sessionId, itemId, action } = (args.request ?? {}) as {
            sessionId?: string;
            itemId?: string;
            action?: { kind?: string };
          };
          if (typeof sessionId !== "string" || typeof itemId !== "string" || action?.kind !== "remove") {
            fail("gateway/bad-request", "invalid updateQueue request");
            return;
          }
          if (itemId === "missing") {
            fail("session/queue-item-not-found", `queue item "${itemId}" not found`);
            return;
          }
          envelope({ accepted: true });
          return;
        }
        if (method === "session/create") {
          sessionCounter += 1;
          const cwd = (args.request as { cwd?: string } | undefined)?.cwd;
          const sessionId = `s-${String(sessionCounter)}`;
          if (typeof cwd === "string" && cwd.length > 0) {
            cwds.set(sessionId, cwd);
            envelope({ sessionId, cwd });
          } else {
            cwds.set(sessionId, "");
            envelope({ sessionId });
          }
          return;
        }
        if (method === "session/selectModel") {
          const { sessionId, ...selection } = args.request as Record<string, string>;
          void sessionId;
          envelope({ selected: selection });
          return;
        }
        if (method === "session/rename") {
          const { sessionId, title } = (args.request ?? {}) as { sessionId?: string; title?: string };
          if (typeof sessionId !== "string" || !cwds.has(sessionId)) {
            fail("session/not-found", `session "${String(sessionId)}" not found`, { sessionId });
            return;
          }
          if (typeof title !== "string" || title.trim().length === 0) {
            fail("session/title-invalid", "session title must contain visible characters");
            return;
          }
          const trimmed = title.trim().slice(0, 80);
          titles.set(sessionId, trimmed);
          const seq = (rpcSeq.get(sessionId) ?? 0) + 1;
          rpcSeq.set(sessionId, seq);
          envelope({ title: trimmed, seq });
          return;
        }
        if (method === "workspace/pinSession" || method === "workspace/unpinSession") {
          const { sessionId } = (args.request ?? {}) as { sessionId?: string };
          if (typeof sessionId !== "string" || !cwds.has(sessionId)) {
            fail("session/not-found", `cannot pin session '${String(sessionId)}'`, { sessionId });
            return;
          }
          if (method === "workspace/pinSession") pinned.add(sessionId);
          else pinned.delete(sessionId);
          envelope({ pinnedSessionIds: [...pinned] });
          pushWorkspace({ type: "pinned", pinnedSessionIds: [...pinned] });
          return;
        }
        if (method === "workspace/archiveSession" || method === "workspace/unarchiveSession") {
          const { sessionId } = (args.request ?? {}) as { sessionId?: string };
          if (method === "workspace/archiveSession" && (typeof sessionId !== "string" || !cwds.has(sessionId))) {
            fail("session/not-found", `cannot archive session '${String(sessionId)}'`, { sessionId });
            return;
          }
          if (method === "workspace/archiveSession" && sessionId === state.runningSession) {
            fail("workspace/session-active", "session is running", { sessionId });
            return;
          }
          if (method === "workspace/archiveSession") archived.add(String(sessionId));
          else archived.delete(String(sessionId));
          envelope({ archivedSessionIds: [...archived] });
          pushWorkspace({ type: "archived", archivedSessionIds: [...archived] });
          return;
        }
        envelope(null);
        return;
      }
      response.writeHead(404).end();
    })().catch(() => {
      response.destroy();
    });
  });

  server.on("upgrade", (request, socket) => {
    const url = new URL(request.url ?? "/", "http://fake");
    if (url.pathname !== "/api/remote.mux" || !cookies.has(String(request.headers.cookie ?? ""))) {
      socket.destroy();
      return;
    }
    const key = String(request.headers["sec-websocket-key"] ?? "");
    const accept = createHash("sha1").update(key + WS_GUID).digest("base64");
    socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
    sockets.add(socket);
    let pending: Buffer = Buffer.alloc(0);
    socket.on("data", (chunk: Buffer) => {
      const { frames, rest } = decodeFrames(Buffer.concat([pending, chunk]));
      pending = rest;
      for (const frame of frames) {
        if (frame.opcode === 8) {
          socket.end();
          return;
        }
        if (frame.opcode !== 1) continue;
        const message = JSON.parse(frame.payload.toString("utf8")) as { type: string; streamId: string; endpoint?: string };
        if (message.type === "open" && message.endpoint === "session/follow") {
          followStreams.push({ streamId: message.streamId, socket });
          sendFrame(socket, { type: "item", streamId: message.streamId, value: { type: "snapshot", session: { sessionId: `follow-${String(followStreams.length)}` } } });
        } else if (message.type === "open" && message.endpoint === "workspace/follow") {
          workspaceStreams.push({ streamId: message.streamId, socket });
          sendFrame(socket, { type: "item", streamId: message.streamId, value: { type: "baseline", value: { items: [], archivedSessionIds: [...archived], pinnedSessionIds: [...pinned] } } });
        } else if (message.type === "cancel") {
          cancels.push(message.streamId);
        }
      }
    });
    socket.on("close", () => sockets.delete(socket));
  });

  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  if (address === null || typeof address === "string") throw new Error("假引擎未取得端口");

  return {
    endpoint: { port: address.port, token },
    get connects() {
      return connects;
    },
    apiCalls,
    followStreams,
    workspaceStreams,
    cancels,
    get sessionList() {
      return state.sessionList;
    },
    set sessionList(value: "ok" | "error" | "absent") {
      state.sessionList = value;
    },
    get runningSession() {
      return state.runningSession;
    },
    set runningSession(value: string | undefined) {
      state.runningSession = value;
    },
    push(streamIndex, value) {
      const stream = followStreams[streamIndex];
      if (stream !== undefined) sendFrame(stream.socket, { type: "item", streamId: stream.streamId, value });
    },
    endStream(streamIndex) {
      const stream = followStreams[streamIndex];
      if (stream !== undefined) sendFrame(stream.socket, { type: "end", streamId: stream.streamId });
    },
    killSockets() {
      for (const socket of sockets) socket.destroy();
      sockets.clear();
    },
    revokeCookies() {
      cookies.clear();
    },
    close: () => new Promise((resolve) => {
      for (const socket of sockets) socket.destroy();
      server.close(() => resolve());
    }),
  };
}
