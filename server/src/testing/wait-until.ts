// 仅供 *.test.ts 与测试夹具使用：按真实条件等待异步落地，替代固定 sleep / 固定 tick 次数
export interface WaitUntilOptions {
  timeoutMs?: number;
  intervalMs?: number;
  description?: string;
}

export async function waitUntil(predicate: () => boolean | Promise<boolean>, options: WaitUntilOptions = {}): Promise<void> {
  const timeoutMs = options.timeoutMs ?? 2_000;
  const intervalMs = options.intervalMs ?? 10;
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    if (await predicate()) return;
    if (Date.now() >= deadline) {
      throw new Error(`waitUntil 超时（${String(timeoutMs)}ms）：${options.description ?? "条件未在限定时间内成立"}`);
    }
    await new Promise((resolve) => setTimeout(resolve, intervalMs));
  }
}
