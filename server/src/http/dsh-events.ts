import type { ServerResponse } from "node:http";
import type { FollowValue } from "../dsh-client/client.js";
import type { DshBridge } from "./dsh-bridge.js";
import { HttpError } from "./errors.js";
import { openSse, pumpFollow, streamBroken } from "./sse.js";

function toFrame(value: FollowValue): unknown {
  switch (value.type) {
    case "snapshot":
      return { kind: "snapshot", snapshot: value };
    case "assistant-stream":
      return { kind: "assistant-stream", frame: value.frame };
    case "event":
      return { kind: "event", seq: value.seq, event: value.event };
  }
}

// 每条 SSE 独占一条 follow 连接：iterator.return() 会卡在 transport 挂起的 next() 后面发不出 cancel 帧，
// 断连只能 close 整条连接让引擎释放流。turn/end 只是帧不收流；流死亡发 notice 关流，客户端重连即触发重建
export async function handleDshEvents(response: ServerResponse, bridge: DshBridge, sessionId: string): Promise<void> {
  if (sessionId.length === 0) throw new HttpError(400, "缺少参数：sessionId");
  const followClient = await bridge.followClient();
  const sse = openSse(response);
  const frames = followClient.follow(sessionId);
  sse.onClose(() => followClient.close());
  pumpFollow(sse, { frames, toFrame, failure: streamBroken, onEnd: () => followClient.close() });
}
