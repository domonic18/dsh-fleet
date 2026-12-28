import { createAgentsService } from "../server/src/agents/service.js";
import type { AgentsService } from "../server/src/agents/service.js";

const TURN_END_TIMEOUT_MS = 180_000;
const PROMPTS = ["用一句话介绍你自己。", "把刚才那句话翻译成英文。"];

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(`断言失败：${message}`);
  console.log(`ok    ${message}`);
}

function watchTurn(service: AgentsService, conversationId: string): { done: Promise<string>; stop(): void } {
  let stop = (): void => {};
  const done = new Promise<string>((resolve, reject) => {
    let turnStatus = "missing";
    const timer = setTimeout(() => {
      stop();
      reject(new Error(`${TURN_END_TIMEOUT_MS}ms 内回合未收尾`));
    }, TURN_END_TIMEOUT_MS);
    const unsubscribe = service.manager.subscribe(conversationId, (payload) => {
      if (payload.kind === "delta" && payload.field === "text") process.stdout.write(payload.delta);
      if (payload.kind === "event" && payload.event.type === "turn-end") turnStatus = payload.event.status;
      if (payload.kind === "status" && payload.conversation.status !== "running") {
        clearTimeout(timer);
        unsubscribe();
        resolve(turnStatus);
      }
    });
    stop = () => {
      clearTimeout(timer);
      unsubscribe();
    };
  });
  return { done, stop };
}

// 手动 L3 验收：真实 claude CLI 两回合全链路对话，数据落持久目录 ~/.dsh-fleet/data/agents。永不进 CI。
async function main(): Promise<void> {
  const service = createAgentsService();
  const { manager } = service;
  try {
    const added = await manager.addWorkspace(process.cwd());
    if (added.workspace === undefined) throw new Error(`工作区未创建：${added.error ?? ""}`);
    const created = await manager.createConversation({ workspaceId: added.workspace.id, agentId: "claude-code" });
    if (created.conversation === undefined) throw new Error(`对话未创建：${created.error ?? ""}`);
    const conversationId = created.conversation.id;
    console.log(`ok    数据目录 ${service.dataDir}，对话 ${conversationId}`);

    for (const text of PROMPTS) {
      console.log(`\n> ${text}`);
      const watch = watchTurn(service, conversationId);
      const accepted = await manager.prompt(conversationId, { text });
      assert(accepted.ok, `回合受理（${text}）`);
      const status = await watch.done;
      process.stdout.write("\n");
      assert(status === "ok", `turn-end ok（收到 ${status}）`);
    }

    const snapshot = manager.snapshot(conversationId);
    const replies = snapshot?.timeline.entries.filter((entry) => entry.type === "item" && entry.item.kind === "assistant") ?? [];
    const fullText = replies.map((entry) => (entry.type === "item" ? String(entry.item.text ?? "") : "")).join("");
    assert(fullText.length > 0, `时间线含 assistant 全文（${String(fullText.length)} 字）`);
    assert(snapshot?.conversation.agentSessionRef !== undefined && snapshot.conversation.agentSessionRef.length > 0, "session_id 已写回对话记录");
    console.log("\nclaude-smoke ok");
  } finally {
    manager.dispose();
  }
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : error);
  process.exit(1);
});
