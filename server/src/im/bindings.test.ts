import { describe, expect, it } from "vitest";
import { memoryTable } from "../agents/memory-table-fixture.js";
import { chatKey, createBindings } from "./bindings.js";
import type { BindingRecord } from "./types.js";

function setup(): { table: ReturnType<typeof memoryTable<BindingRecord>>; bindings: ReturnType<typeof createBindings>; setNow(at: number): void } {
  let clock = 1_700_000_000_000;
  const table = memoryTable<BindingRecord>();
  const bindings = createBindings({ table, now: () => clock });
  return { table, bindings, setNow: (at) => (clock = at) };
}

describe("IM 绑定与配对码", () => {
  it("配对成功后绑定落表，并能从两侧查到", async () => {
    const { table, bindings } = setup();
    const ticket = bindings.beginPair("feishu", "conv-1");
    expect(ticket.code).toMatch(/^\d{6}$/);

    const result = await bindings.pair("feishu", "oc_chat", "ou_owner", ticket.code);
    expect(result.ok).toBe(true);
    expect(table.map.size).toBe(1);
    expect(bindings.findByChat("feishu", "oc_chat")).toMatchObject({ conversationId: "conv-1", channel: "feishu", chatId: "oc_chat" });
    expect(bindings.findByConversation("feishu", "conv-1")?.chatId).toBe("oc_chat");
    expect(bindings.findByChat("other", "oc_chat")).toBeUndefined();
  });

  it("配对码一次性：用过即失效", async () => {
    const { bindings } = setup();
    const ticket = bindings.beginPair("feishu", "conv-1");
    await bindings.pair("feishu", "oc_chat", "ou_owner", ticket.code);
    expect((await bindings.pair("feishu", "oc_chat2", "ou_owner", ticket.code)).ok).toBe(false);
  });

  it("过期配对码无效", async () => {
    const { bindings, setNow } = setup();
    const ticket = bindings.beginPair("feishu", "conv-1");
    setNow(ticket.expiresAt);
    expect((await bindings.pair("feishu", "oc_chat", "ou_owner", ticket.code)).ok).toBe(false);
    expect(bindings.list()).toEqual([]);
  });

  it("同一发送者连续输错 5 次后锁定，锁定期内不再试", async () => {
    const { bindings } = setup();
    for (let index = 0; index < 5; index += 1) {
      const result = await bindings.pair("feishu", "oc_chat", "ou_owner", "000000");
      expect(result.ok).toBe(false);
      if (!result.ok) expect(result.error).toContain("无效或已过期");
    }
    const ticket = bindings.beginPair("feishu", "conv-1");
    const locked = await bindings.pair("feishu", "oc_chat", "ou_owner", ticket.code);
    expect(locked.ok).toBe(false);
    if (!locked.ok) expect(locked.error).toContain("次数过多");
  });

  it("输错次数按发送者分别计，锁定不波及其它人", async () => {
    const { bindings } = setup();
    for (let index = 0; index < 5; index += 1) await bindings.pair("feishu", "oc_chat", "ou_a", "000000");
    const ticket = bindings.beginPair("feishu", "conv-1");
    expect((await bindings.pair("feishu", "oc_chat", "ou_b", ticket.code)).ok).toBe(true);
  });

  it("一个私聊只绑一个对话、一个对话只绑一个私聊：新绑定两边都让位", async () => {
    const { bindings } = setup();
    const first = bindings.beginPair("feishu", "conv-1");
    await bindings.pair("feishu", "oc_chat", "ou_owner", first.code);
    const second = bindings.beginPair("feishu", "conv-2");
    await bindings.pair("feishu", "oc_chat", "ou_owner", second.code);
    expect(bindings.list()).toHaveLength(1);
    expect(bindings.findByChat("feishu", "oc_chat")?.conversationId).toBe("conv-2");

    // conv-1 改绑到另一个私聊：原私聊留着 conv-2，两边各自唯一
    const third = bindings.beginPair("feishu", "conv-1");
    await bindings.pair("feishu", "oc_other", "ou_owner", third.code);
    expect(bindings.list()).toHaveLength(2);
    expect(bindings.findByConversation("feishu", "conv-1")?.chatId).toBe("oc_other");
    expect(bindings.findByChat("feishu", "oc_chat")?.conversationId).toBe("conv-2");
  });

  it("同一对话重新生成配对码：旧码作废", async () => {
    const { bindings } = setup();
    const first = bindings.beginPair("feishu", "conv-1");
    const second = bindings.beginPair("feishu", "conv-1");
    expect((await bindings.pair("feishu", "oc_chat", "ou_owner", first.code)).ok).toBe(false);
    expect((await bindings.pair("feishu", "oc_chat", "ou_owner", second.code)).ok).toBe(true);
  });

  it("解绑：按对话与按会话都能删，损坏的记录按会话也能清掉", async () => {
    const { table, bindings } = setup();
    const ticket = bindings.beginPair("feishu", "conv-1");
    await bindings.pair("feishu", "oc_chat", "ou_owner", ticket.code);
    expect(await bindings.removeByConversation("feishu", "conv-1")).toBe(true);
    expect(await bindings.removeByConversation("feishu", "conv-1")).toBe(false);

    await table.put(chatKey("feishu", "oc_chat"), { channel: "feishu" } as unknown as BindingRecord);
    expect(bindings.list()).toEqual([]);
    expect(bindings.findByChat("feishu", "oc_chat")).toBeUndefined();
    expect(await bindings.removeByChat("feishu", "oc_chat")).toBe(true);
    expect(table.map.size).toBe(0);
  });
});
