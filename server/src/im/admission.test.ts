import { describe, expect, it } from "vitest";
import { createAdmission } from "./admission.js";
import { fakeAdapter, OWNER } from "./im-fixture.js";
import type { InboundMessage } from "./types.js";

function message(overrides: Partial<InboundMessage> = {}): InboundMessage {
  return { chatId: "oc_chat", chatType: "p2p", senderId: OWNER, messageId: "m-1", text: "你好", ...overrides };
}

describe("IM 准入", () => {
  it("所有者私聊放行", () => {
    expect(createAdmission({ now: () => 0 }).check(fakeAdapter(), message())).toBe("allow");
  });

  it("群消息静默忽略", () => {
    expect(createAdmission({ now: () => 0 }).check(fakeAdapter(), message({ chatType: "group" }))).toBe("ignore");
  });

  it("通道没有所有者时一律静默", () => {
    const adapter = fakeAdapter();
    adapter.ownerId = undefined;
    expect(createAdmission({ now: () => 0 }).check(adapter, message())).toBe("ignore");
  });

  it("非所有者：每小时最多一条拒绝，其余静默", () => {
    let clock = 0;
    const admission = createAdmission({ now: () => clock });
    const adapter = fakeAdapter();
    const stranger = message({ senderId: "ou_stranger" });
    expect(admission.check(adapter, stranger)).toBe("refuse");
    expect(admission.check(adapter, stranger)).toBe("ignore");
    clock += 60 * 60 * 1000 - 1;
    expect(admission.check(adapter, stranger)).toBe("ignore");
    clock += 1;
    expect(admission.check(adapter, stranger)).toBe("refuse");
  });

  it("拒绝冷却按发送者分别计", () => {
    const admission = createAdmission({ now: () => 0 });
    const adapter = fakeAdapter();
    expect(admission.check(adapter, message({ senderId: "ou_a" }))).toBe("refuse");
    expect(admission.check(adapter, message({ senderId: "ou_b" }))).toBe("refuse");
    expect(admission.check(adapter, message({ senderId: "ou_a" }))).toBe("ignore");
  });
});
