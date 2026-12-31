const BACKOFF_MAX_MS = 30_000;

// 退避重连：1s → 30s（设备隧道与 IM 事件消费共用，抖动由调用方叠加）
export function reconnectBackoffMs(attempt: number): number {
  return Math.min(1000 * 2 ** attempt, BACKOFF_MAX_MS);
}
